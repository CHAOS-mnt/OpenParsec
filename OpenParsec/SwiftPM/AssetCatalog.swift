// Only part of the SwiftPM/xtool build; not in OpenParsec.xcodeproj.
//
// Linux has no actool, so there is no compiled Assets.car. xtool copies Assets.xcassets into the app as plain
// files, and these overloads take the place of the SwiftUI/UIKit lookups by name.
#if SWIFT_PACKAGE
import SwiftUI
import UIKit

private enum AssetCatalog {
	private struct Contents: Decodable {
		struct ColorEntry: Decodable {
			struct Value: Decodable { let components: [String: String] }
			let color: Value
		}
		struct FileEntry: Decodable { let filename: String? }
		let colors: [ColorEntry]?
		let images: [FileEntry]?
		let symbols: [FileEntry]?
	}

	// SwiftUI may evaluate these on any thread; NSCache is thread-safe
	private static let colorCache = NSCache<NSString, UIColor>()
	private static let imageCache = NSCache<NSString, UIImage>()

	private static func load(_ item: String) -> (directory: URL, contents: Contents)? {
		guard let directory = Bundle.main.resourceURL?.appendingPathComponent("Assets.xcassets/\(item)"),
			let data = try? Data(contentsOf: directory.appendingPathComponent("Contents.json")),
			let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return nil }
		return (directory, contents)
	}

	// Xcode writes components as "0.500", "0x7F" or "127"
	private static func component(_ text: String?) -> CGFloat? {
		guard let text = text else { return nil }
		if text.hasPrefix("0x") { return Int(text.dropFirst(2), radix: 16).map { CGFloat($0) / 255 } }
		guard let value = Double(text) else { return nil }
		return CGFloat(text.contains(".") ? value : value / 255)
	}

	static func color(_ name: String) -> UIColor? {
		if let cached = colorCache.object(forKey: name as NSString) { return cached }
		guard let values = load("\(name).colorset")?.contents.colors?.first?.color.components,
			let red = component(values["red"]), let green = component(values["green"]), let blue = component(values["blue"]),
			let alpha = values["alpha"].flatMap(Double.init) else { return nil }
		let color = UIColor(red: red, green: green, blue: blue, alpha: CGFloat(alpha))
		colorCache.setObject(color, forKey: name as NSString)
		return color
	}

	static func image(_ name: String) -> UIImage? {
		if let cached = imageCache.object(forKey: name as NSString) { return cached }
		guard let (directory, contents) = load("\(name).imageset"),
			let file = contents.images?.compactMap({ $0.filename }).last,
			let image = UIImage(contentsOfFile: directory.appendingPathComponent(file).path) else { return nil }
		imageCache.setObject(image, forKey: name as NSString)
		return image
	}

	// Symbol sets hold an exported SF Symbol named after the original, which iOS 15 and later have built in
	static func systemSymbol(_ name: String) -> String? {
		guard let file = load("\(name).symbolset")?.contents.symbols?.compactMap({ $0.filename }).first else { return nil }
		return (file as NSString).deletingPathExtension
	}
}

extension Color {
	init(_ name: String) {
		guard let color = AssetCatalog.color(name) else {
			assertionFailure("no color \(name) in Assets.xcassets")
			self = .clear
			return
		}
		self.init(color)
	}
}

extension Image {
	init(_ name: String) {
		if let image = AssetCatalog.image(name) {
			self.init(uiImage: image)
		} else if let symbol = AssetCatalog.systemSymbol(name) {
			self.init(systemName: symbol)
		} else {
			assertionFailure("no image \(name) in Assets.xcassets")
			self.init(uiImage: UIImage())
		}
	}
}

extension UIColor {
	@nonobjc convenience init?(named name: String) {
		guard let color = AssetCatalog.color(name) else { return nil }
		self.init(cgColor: color.cgColor)
	}
}
#endif
