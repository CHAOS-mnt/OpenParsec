// Only part of the SwiftPM/xtool build; not in OpenParsec.xcodeproj.
//
// SceneDelegate is named only in Info.plist, so the linker's dead-code stripping removes it and the app starts with
// a black screen. Package.swift makes this function a link root (-u), which keeps the class.
#if SWIFT_PACKAGE
import UIKit

@_cdecl("openparsec_scene_delegate_class")
public func openParsecSceneDelegateClass() -> AnyClass { SceneDelegate.self }
#endif
