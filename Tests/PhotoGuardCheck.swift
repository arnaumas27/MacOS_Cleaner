import Foundation
@main struct Check { static func main() {
  let base = CommandLine.arguments[1]
  print("selfTest", PhotoGuard.selfTestPassed)
  for p in ["clean", "withphoto", "lib.photoslibrary", "clean/a.txt"] { print(p, PhotoGuard.check(URL(fileURLWithPath: base + "/" + p)) ?? "OK") }
  let h = NSHomeDirectory()
  for p in ["/Pictures/x.pdf", "/Documents/a.png", "/Library/Caches/foo/b.png", "/Library/Caches/foo/c.jpg", "/Movies/clip.MOV"] { print(p, PhotoGuard.isProtected(URL(fileURLWithPath: h + p))) }
  print("UserFiles.canTrash ~/Pictures/Photos Library", UserFiles.canTrash(URL(fileURLWithPath: h + "/Pictures/Photos Library.photoslibrary")))
  print("Trasher.isSafe Mail jpg (path ok), check:", PhotoGuard.check(URL(fileURLWithPath: h + "/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/x/IMG.jpg")) ?? "OK")
}}
