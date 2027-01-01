import Foundation
import SwiftUI
import ParsecSDK
import os

var appScheme: ColorScheme = .dark

func localizedString(_ key: String) -> String {
	NSLocalizedString(key, comment: "")
}

func localizedFormat(_ key: String, _ arguments: CVarArg...) -> String {
	String(format: NSLocalizedString(key, comment: ""), locale: Locale.current, arguments: arguments)
}

struct GLBData {
	let SessionKeyChainKey = "OPStoredAuthData"
}

class GLBDataModel {
	static let shared = GLBData()
}

extension String {
	static func fromBuffer(_ ptr: UnsafeMutablePointer<CChar>, length len: Int) -> String {
		// convert C char bytes using the UTF8 encoding
		let nsstr = NSString(bytes: ptr, length: len, encoding: NSUTF8StringEncoding)
		return nsstr! as String
	}
}

struct PictureRect {
	let x: Float
	let y: Float
	let sx: Float
	let sy: Float
}

class CursorPositionHelper {
	static func picture(width xc: Float = CParsec.clientWidth, height yc: Float = CParsec.clientHeight) -> PictureRect {
		let xh = CParsec.hostWidth
		let yh = CParsec.hostHeight
		var sx = xc / xh
		var sy = yc / yh
		switch SettingsHandler.videoScaling {
		case .fit:
			sx = min(sx, sy)
			sy = sx
		case .fill:
			sx = max(sx, sy)
			sy = sx
		case .stretch:
			break
		}
		return PictureRect(x: (xc - xh * sx) / 2, y: (yc - yh * sy) / 2, sx: sx, sy: sy)
	}

	static func toHost(_ xp: Int, _ yp: Int) -> (Int, Int) {
		let p = picture()
		let xa = (Float(xp) - p.x) / p.sx
		let ya = (Float(yp) - p.y) / p.sy

		return (Int(ParsecSDKBridge.clamp(xa, minValue: 0, maxValue: CParsec.hostWidth)), Int(ParsecSDKBridge.clamp(ya, minValue: 0, maxValue: CParsec.hostHeight)))
	}

	static func toClient(_ xa: Int, _ ya: Int) -> (Int, Int) {
		let p = picture()
		let xp = Float(xa) * p.sx + p.x
		let yp = Float(ya) * p.sy + p.y

		return (Int(ParsecSDKBridge.clamp(xp, minValue: 0, maxValue: CParsec.clientWidth)), Int(ParsecSDKBridge.clamp(yp, minValue: 0, maxValue: CParsec.clientHeight)))
	}
}

class SharedModel: ObservableObject {
	@Published var resolutionX = 0
	@Published var resolutionY = 0
	@Published var bitrate = 0
	@Published var encoderFPS = 0
	@Published var hostDefaultBitrate = 0
	@Published var constantFps = false
	@Published var output = "none"
	@Published var displayConfigs: [ParsecDisplayConfig] = []
	@Published var isBlocked = false

	func reset() {
		resolutionX = 0
		resolutionY = 0
		bitrate = 0
		hostDefaultBitrate = 0
		constantFps = false
		output = "none"
		displayConfigs = []
		isBlocked = false
		encoderFPS = 0
	}
}

class DataManager {
	static let model = SharedModel()
}

extension ParsecStatus {
	var isPeerConnectionFailure: Bool {
		self == NAT_ERR_PEER_PHASE || self == NAT_ERR_NO_CANDIDATES || self == NAT_ERR_STUN_PHASE
	}

	var isLocalNetworkFailure: Bool {
		self == NAT_ERR_PEER_PHASE || self == NAT_ERR_NO_CANDIDATES
	}

	func connectionMessage(connecting: Bool = false) -> String {
		let text = readable(connecting: connecting)
		let message = text.contains("(code \(rawValue))") ? "\(text)." : localizedFormat("%@ (code %d).", text, rawValue)
		guard connecting && isLocalNetworkFailure else { return message }
		return message + "\n\n" + localizedString("For a host on the same Wi-Fi, allow OpenParsec in Settings → Privacy & Security → Local Network, then retry. If access is already allowed, check guest Wi-Fi/client isolation, VPN routing, and the host firewall. A working cellular connection does not confirm LAN access.")
	}
	func readable(connecting: Bool = false) -> String {
		let key: String
		switch self {
		case WS_ERR_AUTH:               key = "Authentication failed"
		case WS_ERR_CONNECT:            key = "Can't reach Parsec"
		case WS_ERR_TEAM_DEACTIVATED:   key = "Team account deactivated"
		case NAT_ERR_PEER_PHASE:        key = "Couldn't reach the host"
		case NETWORK_ERR_BG_TIMEOUT:    key = "Timed out in the background"
		case NETWORK_ERR_UNSUPPORTED:   key = "Network not supported"
		case CONNECT_WRN_DECLINED:      key = "Host declined the connection"
		case CONNECT_WRN_NO_PERMISSION: key = "No permission to connect"
		case CONNECT_WRN_NO_ROOM:       key = "Host is full"
		case CONNECT_WRN_CANCELED:      key = "Connection canceled"
		case CONNECT_WRN_PEER_GONE:     key = "Host is offline"
		case HOST_WRN_KICKED:           key = "Kicked by the host"
		case HOST_WRN_SHUTDOWN:         key = "Host shut down"
		case SERVER_ERR_DISPLAY:        key = "Host has no display"
		case SERVER_ERR_RESOLUTION:     key = "Host resolution problem"
		case CAPTURE_ERR_INIT:          key = "Host capture failed"
		case CONNECT_WRN_APPROVAL:      key = "Host didn't approve the connection"
		case CONNECT_WRN_UNCONFIRMED:   key = "Confirm your Parsec account email first"
		case PARSEC_CONNECTING:         key = "Still connecting to the host"
		case PARSEC_NOT_RUNNING:        key = "Connection didn't start"
		case NETWORK_WRN_TIMEOUT:       key = "Network timed out"
		case NETWORK_ERR_SHUTDOWN:      key = "Host ended the connection"
		case NETWORK_ERR_INTERRUPTED:   key = "Connection was interrupted"
		case WS_ERR_GOING_AWAY, WS_ERR_CLOSE: key = "Parsec closed the connection"
		case WS_ERR_READ, WS_ERR_WRITE: key = "Lost the connection to Parsec"
		case NAT_ERR_NO_CANDIDATES:     key = "No network path to the host"
		case NAT_ERR_STUN_PHASE:        key = "Couldn't reach Parsec's network service"
		case SERVER_ERR_NO_USER:        key = "No one is signed in on the host"
		case SERVER_ERR_MAX_RESOLUTION: key = "Host can't stream at this resolution"
		case SERVER_ERR_CLIENT_GONE, SERVER_ERR_CLIENT_ABORT: key = "Host dropped the connection"
		default:
			os_log("%{public}@", "[status] no text for \(rawValue)")
			return localizedFormat(connecting ? "Couldn't connect (code %d)" : "Disconnected (code %d)", rawValue)
		}
		return localizedString(key)
	}

	var isPermanentFailure: Bool {
		switch self {
		case WS_ERR_AUTH, WS_ERR_TEAM_DEACTIVATED,
			 CONNECT_WRN_DECLINED, CONNECT_WRN_NO_PERMISSION, CONNECT_WRN_NO_ROOM,
			 CONNECT_WRN_CANCELED,
			 HOST_WRN_KICKED, HOST_WRN_SHUTDOWN,
			 NETWORK_ERR_UNSUPPORTED, SERVER_ERR_DISPLAY, SERVER_ERR_RESOLUTION,
			 CONNECT_WRN_UNCONFIRMED, SERVER_ERR_NO_USER, CONNECT_WRN_APPROVAL:
			return true
		default:
			return false
		}
	}
}
