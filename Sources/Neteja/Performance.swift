import AppKit
import Darwin
import IOKit
import IOKit.ps

struct MemoryStats: Equatable, Sendable {
    var total: Int64 = 0
    var used: Int64 = 0
    var appMemory: Int64 = 0
    var wired: Int64 = 0
    var compressed: Int64 = 0
    var cached: Int64 = 0
    var swapUsed: Int64 = 0
    var swapTotal: Int64 = 0
    /// 1 = normal, 2 = avís, 4 = crítica.
    var pressureLevel: Int = 1

    var usedFraction: Double { total > 0 ? min(Double(used) / Double(total), 1) : 0 }

    var pressureText: String {
        switch pressureLevel {
        case 4: return L("Crítica")
        case 2: return L("Alta")
        default: return L("Normal")
        }
    }
}

struct BatteryStats: Equatable, Sendable {
    var percent: Int
    var isCharging: Bool
    var onAC: Bool
    var cycleCount: Int?
    var health: Int?
    var condition: String?
}

struct ProcessEntry: Identifiable, Equatable, Sendable {
    let pid: Int32
    var id: Int32 { pid }
    let uid: UInt32
    let cpu: Double
    let memory: Int64
    let path: String
    var name: String
    var bundleID: String?
    var bundleURL: URL?

    var isOwnedByUser: Bool { uid == getuid() }
}

enum SystemStats {
    static func memory() -> MemoryStats {
        var stats = MemoryStats()
        stats.total = Int64(ProcessInfo.processInfo.physicalMemory)

        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = Int64(vm_kernel_page_size)
            let internalPages = Int64(vm.internal_page_count)
            let purgeable = Int64(vm.purgeable_count)
            stats.appMemory = max(internalPages - purgeable, 0) * page
            stats.wired = Int64(vm.wire_count) * page
            stats.compressed = Int64(vm.compressor_page_count) * page
            stats.cached = (Int64(vm.external_page_count) + purgeable) * page
            stats.used = stats.appMemory + stats.wired + stats.compressed
        }

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            stats.swapUsed = Int64(swap.xsu_used)
            stats.swapTotal = Int64(swap.xsu_total)
        }

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            stats.pressureLevel = Int(level)
        }
        return stats
    }

    /// Mitjana de càrrega d'1, 5 i 15 minuts.
    static func loadAverage() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return [] }
        return loads
    }

    static var cpuCount: Int { ProcessInfo.processInfo.activeProcessorCount }

    static var uptime: TimeInterval {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &boot, &size, nil, 0) == 0 else { return ProcessInfo.processInfo.systemUptime }
        return Date().timeIntervalSince1970 - TimeInterval(boot.tv_sec)
    }

    static func battery() -> BatteryStats? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            var stats = BatteryStats(percent: max > 0 ? current * 100 / max : current,
                                     isCharging: desc[kIOPSIsChargingKey] as? Bool ?? false,
                                     onAC: (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue,
                                     cycleCount: nil, health: nil,
                                     condition: desc["BatteryHealthCondition"] as? String)
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if service != 0 {
                var props: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let dict = props?.takeRetainedValue() as? [String: Any] {
                    stats.cycleCount = dict["CycleCount"] as? Int
                    let design = dict["DesignCapacity"] as? Int ?? 0
                    let full = (dict["AppleRawMaxCapacity"] as? Int) ?? (dict["NominalChargeCapacity"] as? Int) ?? 0
                    if design > 0, full > 0 { stats.health = Swift.min(100, full * 100 / design) }
                }
                IOObjectRelease(service)
            }
            return stats
        }
        return nil
    }

    /// Llista de processos amb `ps` (CPU instantània i memòria resident).
    static func processes() -> [ProcessEntry] {
        let output = Shell.run("/bin/ps", ["-axww", "-o", "pid=,uid=,pcpu=,rss=,comm="])
        var entries: [ProcessEntry] = []
        for line in output.stdout.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, let pid = Int32(parts[0]), let uid = UInt32(parts[1]),
                  let cpu = Double(parts[2]), let rss = Int64(parts[3]) else { continue }
            let path = String(parts[4])
            entries.append(ProcessEntry(pid: pid, uid: uid, cpu: cpu, memory: rss * 1024, path: path,
                                        name: (path as NSString).lastPathComponent))
        }
        return entries
    }
}

@MainActor
final class PerformanceModel: ObservableObject {
    @Published private(set) var memory = MemoryStats()
    @Published private(set) var load: [Double] = []
    @Published private(set) var battery: BatteryStats?
    @Published private(set) var uptime: TimeInterval = 0
    @Published private(set) var topCPU: [ProcessEntry] = []
    @Published private(set) var topMemory: [ProcessEntry] = []
    @Published var message: String?

    private var timer: Timer?
    private var refreshing = false

    /// Apps del sistema que no s'ofereixen per tancar encara que siguin de l'usuari.
    private static let neverQuit: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.systemuiserver",
                                                 "com.apple.loginwindow", "com.apple.controlcenter", "com.apple.WindowManager"]

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            let snapshot = await background(.utility) {
                (SystemStats.memory(), SystemStats.loadAverage(), SystemStats.battery(), SystemStats.uptime, SystemStats.processes())
            }
            memory = snapshot.0
            load = snapshot.1
            battery = snapshot.2
            uptime = snapshot.3
            // Només s'enriqueixen (nom i icona d'app) els que es mostren: és la part cara.
            let processes = snapshot.4
            topCPU = processes.sorted { $0.cpu > $1.cpu }.prefix(15).map(enrich)
            topMemory = processes.sorted { $0.memory > $1.memory }.prefix(15).map(enrich)
            refreshing = false
        }
    }

    private func enrich(_ entry: ProcessEntry) -> ProcessEntry {
        var e = entry
        if let app = NSRunningApplication(processIdentifier: entry.pid) {
            e.name = app.localizedName ?? e.name
            e.bundleID = app.bundleIdentifier
            e.bundleURL = app.bundleURL
        } else if let range = entry.path.range(of: ".app/Contents/MacOS/") {
            // Processos ajudants d'una app: mostrem el nom i la icona de l'app.
            let appPath = String(entry.path[..<range.lowerBound]) + ".app"
            e.bundleURL = URL(fileURLWithPath: appPath)
        }
        return e
    }

    /// Només apps normals de l'usuari, que no siguin Neteja ni peces bàsiques del sistema.
    func canQuit(_ entry: ProcessEntry) -> Bool {
        guard entry.isOwnedByUser, entry.pid != getpid(),
              let app = NSRunningApplication(processIdentifier: entry.pid),
              app.activationPolicy == .regular,
              let id = app.bundleIdentifier, !Self.neverQuit.contains(id) else { return false }
        return true
    }

    func quit(_ entry: ProcessEntry) {
        guard canQuit(entry), let app = NSRunningApplication(processIdentifier: entry.pid) else { return }
        let ok = app.terminate()
        message = ok ? L("S'ha demanat a %@ que es tanqui.", entry.name) : L("No s'ha pogut tancar %@.", entry.name)
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            refresh()
        }
    }

    // MARK: - Consells

    var tips: [String] {
        var out: [String] = []
        let days = Int(uptime / 86_400)
        if days >= 7 {
            out.append(L("Fa %ld dies que no reinicies el Mac. Reinicia'l: allibera memòria i aplica actualitzacions pendents.", days))
        }
        if memory.swapUsed > 2 * 1_073_741_824 || memory.pressureLevel >= 2 {
            out.append(L("El Mac està fent servir molta memòria d'intercanvi (%@). Tanca apps que no facis servir o reinicia el Mac.", memory.swapUsed.formattedBytes))
        }
        if let first = load.first, first > Double(SystemStats.cpuCount) {
            out.append(L("El processador va molt carregat. Mira quins processos fan servir més CPU."))
        }
        if let health = battery?.health, health < 80 {
            out.append(L("La bateria conserva el %ld%% de la capacitat original. Potser convé revisar-la.", health))
        }
        return out
    }
}

extension TimeInterval {
    var uptimeText: String {
        let total = Int(self)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return L("%ld d %ld h", days, hours) }
        if hours > 0 { return L("%ld h %ld min", hours, minutes) }
        return L("%ld min", minutes)
    }
}
