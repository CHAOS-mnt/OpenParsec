import Testing
@testable import InputLogic

// USB HID usages: 4 = A, 30 = 1, 41 = Esc, 44 = Space, 57 = Caps Lock, 58 = F1, 224 = Left Ctrl, 230 = Right Alt
// #expect cannot call mutating methods, so the tests drive the router through a reference.
private final class Router {
	private var router = KoreanKeyboardRouter()
	var repeatKey: Int? { router.repeatKey }

	func handle(code: Int, pressed: Bool, capsEscapeFn: Bool = false) -> [KoreanKeyboardRouter.Event] {
		router.handle(code: code, pressed: pressed, capsEscapeFn: capsEscapeFn)
	}

	func reset() -> [KoreanKeyboardRouter.Event] { router.reset() }
}

struct KoreanKeyboardRouterTests {
	typealias Event = KoreanKeyboardRouter.Event

	@Test func forwardsAnOrdinaryKey() {
		let router = Router()
		#expect(router.handle(code: 4, pressed: true) == [Event(code: 4, pressed: true)])
		#expect(router.repeatKey == 4)
		#expect(router.handle(code: 4, pressed: true) == [])
		#expect(router.handle(code: 4, pressed: false) == [Event(code: 4, pressed: false)])
		#expect(router.repeatKey == nil)
	}

	@Test func rightAltTogglesTheLanguageOnce() {
		let router = Router()
		#expect(router.handle(code: 230, pressed: true) == [Event(code: 230, pressed: true), Event(code: 230, pressed: false)])
		#expect(router.handle(code: 230, pressed: true) == [])
		#expect(router.handle(code: 230, pressed: false) == [])
	}

	@Test func controlSpaceReleasesControlBeforeToggling() {
		let router = Router()
		#expect(router.handle(code: 224, pressed: true) == [Event(code: 224, pressed: true)])
		#expect(router.handle(code: 44, pressed: true) == [
			Event(code: 224, pressed: false), Event(code: 230, pressed: true), Event(code: 230, pressed: false),
		])
		#expect(router.handle(code: 44, pressed: false) == [])
		#expect(router.handle(code: 224, pressed: false) == [])
	}

	@Test func capsLockIsEscapeWhenTapped() {
		let router = Router()
		#expect(router.handle(code: 57, pressed: true, capsEscapeFn: true) == [])
		#expect(router.handle(code: 57, pressed: false, capsEscapeFn: true) == [Event(code: 41, pressed: true), Event(code: 41, pressed: false)])
	}

	@Test func capsLockLayerSendsFunctionKeys() {
		let router = Router()
		_ = router.handle(code: 57, pressed: true, capsEscapeFn: true)
		#expect(router.handle(code: 30, pressed: true, capsEscapeFn: true) == [Event(code: 58, pressed: true)])
		#expect(router.handle(code: 57, pressed: false, capsEscapeFn: true) == [])
		#expect(router.handle(code: 30, pressed: false, capsEscapeFn: true) == [Event(code: 58, pressed: false)])
	}

	@Test func resetReleasesEverythingHeld() {
		let router = Router()
		_ = router.handle(code: 4, pressed: true)
		_ = router.handle(code: 224, pressed: true)
		#expect(router.reset() == [Event(code: 4, pressed: false), Event(code: 224, pressed: false)])
		#expect(router.handle(code: 4, pressed: false) == [])
	}
}
