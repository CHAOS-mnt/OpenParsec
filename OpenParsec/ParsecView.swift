import SwiftUI
import ParsecSDK
import Foundation
import AVFoundation
import Combine

struct ParsecStatusBar: View {
	@Binding var showMenu: Bool
	@State var metricInfo: String = "Loading..."
	@State var renderInfo = ""
	@Binding var showDCAlert: Bool
	@Binding var DCAlertText: String
	@Binding var isReconnecting: Bool
	@Binding var connectionLost: Bool
	@Binding var waitingForNetwork: Bool
	@Binding var waitingForStream: Bool
	@State var networkFailureSince: Date?
	@State var frameHeld = false
	@State var parsecViewController: ParsecViewController?
	@State var wasDisconnected: Bool = true
	@State var liveSince: CFTimeInterval?
	@State var seenInterfaceChanges = NetworkWatcher.shared.interfaceChanges
	let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
	let onSilentDisconnect: () -> Void

	init(showMenu: Binding<Bool>, showDCAlert: Binding<Bool>, DCAlertText: Binding<String>, parsecViewController: ParsecViewController, isReconnecting: Binding<Bool>, connectionLost: Binding<Bool>, waitingForNetwork: Binding<Bool>, waitingForStream: Binding<Bool>, onSilentDisconnect: @escaping () -> Void) {
		_showMenu = showMenu
		_showDCAlert = showDCAlert
		_DCAlertText = DCAlertText
		_isReconnecting = isReconnecting
		_connectionLost = connectionLost
		_waitingForNetwork = waitingForNetwork
		_waitingForStream = waitingForStream
		self.parsecViewController = parsecViewController
		self.onSilentDisconnect = onSilentDisconnect
	}

	var body: some View {
		// Overlay elements
		if showMenu || SettingsHandler.alwaysShowStatus {
			VStack {
				Text(metricInfo)
					.frame(minWidth: 200, maxWidth: .infinity, maxHeight: 20)
					.multilineTextAlignment(.leading)
					.font(.system(size: 10))
					.lineSpacing(20)
					.lineLimit(nil)
				if !renderInfo.isEmpty {
					Text(renderInfo)
						.frame(minWidth: 200, maxWidth: .infinity, maxHeight: 20)
						.font(.system(size: 10))
				}
			}
			.background(Rectangle().fill(Color("BackgroundPrompt").opacity(0.75)))
			.foregroundColor(Color("Foreground"))
			.frame(maxHeight: .infinity, alignment: .top)
			.zIndex(1)
			.edgesIgnoringSafeArea(.all)

		}
		EmptyView()
			.onReceive(timer) { _ in
				poll()
			}
	}

	var deviceState: String {
		var states: [String] = []
		if ProcessInfo.processInfo.isLowPowerModeEnabled { states.append(localizedString("Low Power")) }
		switch ProcessInfo.processInfo.thermalState {
		case .fair: states.append(localizedString("Warm"))
		case .serious: states.append(localizedString("Hot"))
		case .critical: states.append(localizedString("Very Hot"))
		default: break
		}
		return states.isEmpty ? "" : "    " + states.joined(separator: "    ")
	}

	func holdFrame(_ hold: Bool) {
		var pumping = false
		if #available(iOS 15.0, *) { pumping = PictureInPictureManager.shared.isPumping }
		if hold {
			frameHeld = true
			if !pumping { ParsecBackgroundManager.shared.glkViewController?.isPaused = true }
		} else if frameHeld {
			frameHeld = false
			if !pumping { ParsecBackgroundManager.shared.glkViewController?.isPaused = false }
		}
	}

	func pictureBack() {
		guard isReconnecting, liveSince != nil else { return }
		ParsecBackgroundManager.shared.onNextFrame = nil
		liveSince = nil
		withAnimation(.easeOut(duration: 0.3)) {
			isReconnecting = false
			waitingForStream = false
		}
		appNote("[reconnect] picture back")
	}

	func poll() {
		guard UIApplication.shared.applicationState != .inactive else { return }
		if showDCAlert || ParsecBackgroundManager.shared.isPaused || ParsecBackgroundManager.shared.endedByUser {
			return
		}

		var pcs = ParsecClientStatus()
		var status = CParsec.getStatusEx(&pcs)

		var pipActive = false
		if #available(iOS 15.0, *) {
			pipActive = PictureInPictureManager.shared.isPiPActive
		}
		let offline = NetworkWatcher.shared.noNetwork

		if waitingForNetwork {
			if offline {
				holdFrame(true)
				return
			}
			waitingForNetwork = false
			if let peerId = ParsecBackgroundManager.shared.lastPeerId {
				let mgr = ParsecBackgroundManager.shared
				mgr.reconnectAttempts = 1
				appNote("[reconnect] network back, reconnecting")
				isReconnecting = true
				parsecViewController?.resetKeyState()
				CParsec.reconnect(peerId)
				mgr.reconnectStartTime = Date()
				return
			}
		}

		if status == PARSEC_OK && !isReconnecting && !pipActive {
			if offline {
				appNote("[stream] no network, not waiting on sdk")
				status = NETWORK_ERR_INTERRUPTED
			} else if SettingsHandler.autoReconnect && NetworkWatcher.shared.interfaceChanges != seenInterfaceChanges {
				appNote("[stream] network interface changed, reconnecting")
				status = NETWORK_ERR_INTERRUPTED
			}
		}
		seenInterfaceChanges = NetworkWatcher.shared.interfaceChanges

		if status == PARSEC_OK && pcs.networkFailure && !isReconnecting && !pipActive {
			if networkFailureSince == nil { networkFailureSince = Date() }
			let lost = Date().timeIntervalSince(networkFailureSince!)
			let justResumed = Date().timeIntervalSince(ParsecBackgroundManager.shared.resumedAt ?? .distantPast) < 10
			connectionLost = true
			if lost >= 3 || justResumed {
				networkFailureSince = nil
				connectionLost = false
				ParsecBackgroundManager.shared.resumedAt = nil
				status = NETWORK_ERR_INTERRUPTED
				appNote("[stream] network failure held, treating it as a lost connection")
			}
		} else {
			networkFailureSince = nil
			connectionLost = false
		}

		if status != PARSEC_OK {
			liveSince = nil
			waitingForStream = false
			ParsecBackgroundManager.shared.onNextFrame = nil
			holdFrame(true)
			if ParsecBackgroundManager.shared.isMarkedForReconnect {
				return
			}

			if offline && !pipActive {
				isReconnecting = false
				connectionLost = false
				if SettingsHandler.autoReconnect && ParsecBackgroundManager.shared.lastPeerId != nil {
					ParsecBackgroundManager.shared.reconnectAttempts = 0
					waitingForNetwork = true
					appNote("[stream] no network, waiting")
					return
				}
				appNote("[stream] ended, no network, alert")
				DCAlertText = localizedString("No network connection")
				showDCAlert = true
				return
			}

			let setupFailure = isReconnecting ? CParsec.setupError.flatMap { $0.at > ParsecBackgroundManager.shared.reconnectStartTime ? $0.line : nil } : nil

			if status == PARSEC_CONNECTING && isReconnecting && setupFailure == nil {
				if Date().timeIntervalSince(ParsecBackgroundManager.shared.reconnectStartTime) < 15 {
					return
				}
			}

			if status == CONNECT_WRN_APPROVAL && isReconnecting && setupFailure == nil {
				if Date().timeIntervalSince(ParsecBackgroundManager.shared.reconnectStartTime) < 60 {
					return
				}
			}

			// PiP: connection died (screen lock killed GPU). Kill connection+audio once,
			// subsequent polls exit via isMarkedForReconnect above.
			if pipActive {
				appNote("[stream] lost during picture in picture, status %d, reconnect owed", status.rawValue)
				CParsec.disconnect()
				try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
				ParsecBackgroundManager.shared.connectionDidEnd()
				ParsecBackgroundManager.shared.markForReconnect()
				wasDisconnected = true
				return
			}

			let signInLost = isReconnecting && [WS_ERR_READ, WS_ERR_WRITE, WS_ERR_CONNECT, WS_ERR_CLOSE, WS_ERR_INVALID_MSG].contains(status)
			let retrySetupOnce = (setupFailure != nil || signInLost) && ParsecBackgroundManager.shared.reconnectAttempts == 0
			if SettingsHandler.autoReconnect || retrySetupOnce, !status.isPermanentFailure || (status == CONNECT_WRN_APPROVAL && setupFailure != nil), let peerId = ParsecBackgroundManager.shared.lastPeerId {
				let mgr = ParsecBackgroundManager.shared
				if mgr.reconnectAttempts < 3 {
					let gap: TimeInterval = mgr.reconnectAttempts == 0 ? 0 : mgr.reconnectAttempts == 1 ? 2 : 5
					if Date().timeIntervalSince(mgr.reconnectStartTime) < gap {
						return
					}
					mgr.reconnectAttempts += 1
					if let setupFailure {
						appNote("[reconnect] attempt %d after status %d, SDK setup failed: %@", mgr.reconnectAttempts, status.rawValue, setupFailure)
					} else {
						appNote("[reconnect] attempt %d after status %d", mgr.reconnectAttempts, status.rawValue)
					}
					isReconnecting = true
					parsecViewController?.resetKeyState()
					CParsec.reconnect(peerId)
					mgr.reconnectStartTime = Date()
					return
				}
				mgr.reconnectAttempts = 0
			}

			isReconnecting = false
			wasDisconnected = true
			let silent = SettingsHandler.autoReconnect && !SettingsHandler.errorPrompts && !status.isPermanentFailure
			appNote("[stream] ended, status %d, %@", status.rawValue, localizedString(silent ? "silent" : "alert"))
			if silent {
				// silent: auto-reconnect spent its retries, dont nag with an alert
				onSilentDisconnect()
			} else {
				if status == CONNECT_WRN_APPROVAL { CParsec.disconnect() }
				DCAlertText = status.connectionMessage()
				showDCAlert = true
			}
			return
		}

		holdFrame(connectionLost)

		if isReconnecting {
			if liveSince == nil {
				liveSince = CACurrentMediaTime()
				withAnimation(.easeInOut(duration: 0.2)) { waitingForStream = true }
				ParsecBackgroundManager.shared.onNextFrame = { pictureBack() }
				ParsecBackgroundManager.shared.reconnectAttempts = 0
				appNote("[reconnect] live again")
				ParsecView.getHostUserData()
				// SDK forgets stream dims on reconnect, re-send them so the frame fills not corners
				if let vc = parsecViewController {
					let viewport = vc.streamViewportFrame(in: vc.view.bounds)
					CParsec.setFrame(viewport.width, viewport.height, UIScreen.main.scale)
				}
			}
			if CParsec.runningRenderer != .metal || CACurrentMediaTime() - liveSince! > 6 {
				pictureBack()
			}
		}

		if showMenu || SettingsHandler.alwaysShowStatus {
			let str = String.fromBuffer(&pcs.decoder.0.name.0, length: 16).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
			let stats = pcs.`self`.metrics.0
			var parts = [
				localizedFormat("Decode %@ ms", String(format: "%.2f", stats.decodeLatency)),
				localizedFormat("Encode %@ ms", String(format: "%.2f", stats.encodeLatency)),
				localizedFormat("Network %@ ms (%@)", String(format: "%.2f", stats.networkLatency), NetworkWatcher.shared.interfaceDescription),
				localizedFormat("Bitrate %@ Mbps", String(format: "%.2f", stats.bitrate)),
				localizedFormat("Queue %@", String(stats.queuedFrames)),
				localizedFormat("Draw %@ fps (%@)", String(format: "%.0f", CParsec.drawRate), CParsec.rendererName),
				localizedFormat("%@x%@ %@ %@", String(pcs.decoder.0.width), String(pcs.decoder.0.height), localizedString(pcs.decoder.0.h265 ? "H265" : "H264"), localizedString(pcs.decoder.0.color444 ? "4:4:4" : "4:2:0"))
			]
			if DataManager.model.encoderFPS > 0 { parts.append(localizedFormat("Host %@ fps", String(DataManager.model.encoderFPS))) }
			if !str.isEmpty { parts.append(str) }
			metricInfo = parts.joined(separator: "    ") + (deviceState.isEmpty ? "" : "    " + deviceState.trimmingCharacters(in: .whitespaces))
			renderInfo = SettingsHandler.showRenderStats && CParsec.runningRenderer == .metal ? CParsec.renderStats : ""
		}
	}


}

// CRITICAL: This class exists to PERSIST the ParsecViewController instance across SwiftUI view updates.
// Do not remove or change to a struct. If ParsecViewController is recreated, the keyboard responder chain breaks.
class ParsecSession: ObservableObject {
    let controller: ParsecViewController

    init() {
        self.controller = ParsecViewController()
    }
}

struct MenuRowsHeightKey: PreferenceKey {
	static let defaultValue: CGFloat = 0

	static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
		value = max(value, nextValue())
	}
}

struct ParsecView: View {
	var controller: ContentView?

	@State var showDCAlert: Bool = false
	@State var DCAlertText: String = "Disconnected (reason unknown)"
	@State var metricInfo: String = "Loading..."

	@State var hideOverlay: Bool = false
	@State var hideKeyboardButton: Bool = false
	@State var koreanKeyboard: Bool = false
	@AppStorage("keyboardHintShown") var keyboardHintShown: Bool = false
	@AppStorage("keyboardPanHintShown") var keyboardPanHintShown: Bool = false
	@State var hint: String?
	@State var showMenu: Bool = false
	@State var menuRowsHeight: CGFloat = 0
	@ScaledMetric var menuWidth: CGFloat = 298
	@AppStorage("menuSwipeHintShown") var menuSwipeHintShown: Bool = false

	@State var showKeyboard: Bool = false
	@State var zoomEnabled: Bool = false
	@Environment(\.verticalSizeClass) var verticalSizeClass

	@State var muted: Bool = false
	@State var preferH265: Bool = true
	@State var isReconnecting: Bool = false
	@State var connectionLost: Bool = false
	@State var showSettings: Bool = false
	@State var decoderAtOpen: DecoderPref = .h264
	@State var fpsAtOpen: Int = 0
	@State var pipAtOpen: Bool = false
	@State var resolutionAtOpen: ParsecResolution = .client
	@State var bitrateAtOpen: Int = 0
	@State var waitingForNetwork: Bool = false
	@State var waitingForStream: Bool = false

	@State var resolutions: [ParsecResolution]
	@State var bitrates: [Int]

    // Persist the VC across view updates using StateObject.
    // CRITICAL: Changing this to @State or a simple var will break the keyboard after menu interactions.
	@StateObject var session = ParsecSession()

    // Observer shared state for updates
    @ObservedObject var dataModel = DataManager.model
	@ObservedObject var settingsStore = SettingsStore.shared

    // Computed property for convenience refactoring
    var parsecViewController: ParsecViewController {
        return session.controller
    }

	// @State var showDisplays: Bool = false

	init(_ controller: ContentView?) {
		self.controller = controller

		_muted = State(initialValue: SettingsHandler.startMuted)
		_zoomEnabled = State(initialValue: SettingsHandler.zoomEnabled)
		_resolutions = State(initialValue: ParsecResolution.resolutions)
		_bitrates = State(initialValue: ParsecResolution.bitrates)

    }

    // We need to set up the callback somewhere safer than init.
    // 'onAppear' is a good place, or inside the init of ParsecSession if possible (but it doesn't have access to binding).
    // Let's use onAppear/post.

	var body: some View {
		ZStack {

			UIViewControllerWrapper(self.parsecViewController)
				.zIndex(1)
				.prefersPersistentSystemOverlaysHidden()

			ParsecStatusBar(showMenu: $showMenu, showDCAlert: $showDCAlert, DCAlertText: $DCAlertText, parsecViewController: parsecViewController, isReconnecting: $isReconnecting, connectionLost: $connectionLost, waitingForNetwork: $waitingForNetwork, waitingForStream: $waitingForStream, onSilentDisconnect: { disconnect() })

			if isReconnecting || connectionLost || waitingForNetwork {
				VStack(spacing: 12) {
					VStack(spacing: 12) {
						if waitingForNetwork {
							Image(systemName: "wifi.slash")
								.font(.system(size: 34, weight: .medium))
								.foregroundColor(.white)
						} else {
							ActivityIndicator(isAnimating: .constant(true), style: .large, tint: .white)
						}
						Text(overlayTitle)
							.font(.system(size: 16, weight: .medium))
							.foregroundColor(.white)
							.id(waitingForStream)
							.transition(.opacity)
						if waitingForNetwork {
							Text("OpenParsec will reconnect when you're back online")
								.font(.system(size: 13))
								.foregroundColor(.white)
								.opacity(0.7)
						}
						Button(action: { disconnect() }) {
							Text("Close")
								.font(.system(size: 15, weight: .semibold))
								.foregroundColor(.white)
								.padding(.horizontal, 20)
								.frame(minHeight: 44)
								.background(Color.white.opacity(0.2))
								.cornerRadius(8)
						}
						.padding(.top, 4)
					}
					.padding(.horizontal, 24)
					.padding(.vertical, 20)
					.background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.75)))
					if settingsStore.showConnectionLog {
						ConnectionLogPanel()
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.background(Color.black.opacity(0.6))
				.transition(.asymmetric(insertion: .identity, removal: .opacity))
				.zIndex(10)
			}

			if dataModel.isBlocked {
				Text("Host is using the machine")
					.foregroundColor(.white)
					.padding(.horizontal, 16)
					.padding(.vertical, 10)
					.background(Color("BackgroundPrompt").opacity(0.85))
					.cornerRadius(8)
					.zIndex(3)
			}

			if let hint = hint {
				Text(hint)
					.multilineTextAlignment(.center)
					.foregroundColor(.white)
					.padding(.horizontal, 16)
					.padding(.vertical, 10)
					.background(Color("BackgroundPrompt").opacity(0.85))
					.cornerRadius(8)
					.padding(.top, showKeyboard ? 100 : 0)
					.frame(maxHeight: .infinity, alignment: showKeyboard ? .top : .center)
					.allowsHitTesting(false)
					.zIndex(3)
			}

			HStack(alignment: .top, spacing: 0) {
				VStack {
					if !hideOverlay {
						HStack {
							Button(action: {
								if showMenu {
									showMenu = false
								} else {
									showMenu = true
									ParsecView.getHostUserData()
								}
							}) {
								Image("IconTransparent")
									.resizable()
									.aspectRatio(contentMode: .fit)
									.frame(width: 48, height: 48)
									.background(Rectangle().fill(Color("BackgroundPrompt").opacity(showMenu ? 0.75 : 1)))
									.cornerRadius(8)
									.opacity(showMenu ? 1 : 0.25)
							}
							.padding()
							.edgesIgnoringSafeArea(.all)
							Spacer()
						}
					}
					if !hideKeyboardButton {
						HStack {
							Button(action: toggleKeyboard) {
								Image(systemName: "keyboard")
									.resizable()
									.aspectRatio(contentMode: .fit)
									.frame(width: 32, height: 32)
									.foregroundColor(Color("Foreground"))
									.padding(8)
									.background(Rectangle().fill(Color("BackgroundPrompt").opacity(showKeyboard ? 0.75 : 0.5)))
									.cornerRadius(8)
							}
							.padding(.leading)
							.edgesIgnoringSafeArea(.all)
							Spacer()
						}
					}
					if koreanKeyboard && !hideOverlay {
						HStack {
							Button(action: { parsecViewController.toggleKoreanInput() }) {
								Text("한/영")
									.font(.system(size: 16, weight: .semibold))
									.foregroundColor(Color("Foreground"))
									.padding(10)
									.background(Rectangle().fill(Color("BackgroundPrompt").opacity(0.5)))
									.cornerRadius(8)
							}
							.accessibilityLabel("Toggle Korean input on Windows")
							.padding(.leading)
							.edgesIgnoringSafeArea(.all)
							Spacer()
						}
					}
					if showMenu && verticalSizeClass != .compact {
						HStack {
							menuPanel
							Spacer()
						}
						.layoutPriority(1)
					}
					Spacer()
				}
				.fixedSize(horizontal: showMenu && verticalSizeClass == .compact, vertical: false)
				if showMenu && verticalSizeClass == .compact {
					menuPanel
						.padding(.top)
					Spacer()
				}
			}
			.zIndex(2)
		}
		.statusBarHidden(SettingsHandler.hideStatusBar)
		.alert(isPresented: $showDCAlert) {
			Alert(title: Text(DCAlertText),
				  message: DCAlertText == localizedString("No network connection") ? Text("Reconnect once you're back online") : nil,
				  primaryButton: .default(Text("Reconnect"), action: {
					guard let peerId = ParsecBackgroundManager.shared.lastPeerId else {
						disconnect()
						return
					}
					if NetworkWatcher.shared.noNetwork {
						DispatchQueue.main.async {
							DCAlertText = localizedString("No network connection")
							showDCAlert = true
						}
						return
					}
					showDCAlert = false
					reconnectTo(peerId)
				  }),
				  secondaryButton: .cancel(Text("Close"), action: {disconnect()}))
		}
		.onChange(of: showSettings) { open in
			parsecViewController.keysPaused = open
			if !open { applyStreamSettings() }
		}
		.onChange(of: isReconnecting) { reconnecting in
			if !reconnecting {
				CParsec.setMuted(muted)
				if muted { CParsec.pause(video: false, audio: true) }
			}
		}
		.onChange(of: isReconnecting || waitingForNetwork || showDCAlert) { interrupted in
			if interrupted { parsecViewController.setKeyboardVisible(false) }
		}
		.onAppear(perform: post)
		.onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ParsecBackgroundDisconnect"))) { _ in
			if #available(iOS 15.0, *) {
				if PictureInPictureManager.shared.isPiPActive {
					return
				}
			}
			disconnect(isBackgroundDisconnect: true)
		}
		.frame(minHeight: 0, maxHeight: .infinity)
		.edgesIgnoringSafeArea(.all)
		.overlay(SettingsView(visible: $showSettings))

	}

	private var menuRowHeight: CGFloat { verticalSizeClass == .compact ? 35 : 44 }

	private func sessionRow(_ title: LocalizedStringKey, _ icon: String, _ value: String? = nil, picker: Bool = false) -> some View {
		HStack(spacing: 10) {
			Image(systemName: icon).frame(width: 22).foregroundColor(.streamAccent)
			Text(title).foregroundColor(.white).multilineTextAlignment(.leading)
			Spacer(minLength: 2)
			if let value {
				Text(value).font(.footnote.bold()).monospacedDigit()
					.foregroundColor(value == localizedString("OFF") ? .white.opacity(0.65) : .streamAccent)
			}
			if picker { Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundColor(.gray) }
		}
		.font(.subheadline.weight(.medium))
		.padding(.horizontal, 12)
		.frame(maxWidth: .infinity, minHeight: menuRowHeight)
		.background(Color.streamSurface, in: RoundedRectangle(cornerRadius: 11))
		.contentShape(Rectangle())
	}

	var menuPanel: some View {
		VStack(spacing: 3) {
			ScrollView {
				VStack(spacing: 3) {
					Button(action: disableOverlay) {
						sessionRow("Hide Buttons", "eye.slash")
					}
					Button(action: toggleMute) {
						sessionRow("Sound", muted ? "speaker.slash" : "speaker.wave.2", localizedString(muted ? "OFF" : "ON"))
					}
					Menu {
						ForEach(resolutions, id: \.self) { resolution in
							Button(action: {
								changeResolution(res: resolution)
							}) {
								if resolution.width == dataModel.resolutionX && resolution.height == dataModel.resolutionY {
									Label(resolution.desc, systemImage: "checkmark")
								} else {
									Text(resolution.desc)
								}
							}
						}
					} label: {
						sessionRow("Resolution", "display", dataModel.resolutionX == 0 ? ParsecResolution.host.desc : "\(dataModel.resolutionX)×\(dataModel.resolutionY)", picker: true)
					}
					Menu {
						Button(action: {
							changeBitRate(bitrate: 0)
						}) {
							if settingsStore.bitrate == 0 {
								Label("Host Default", systemImage: "checkmark")
							} else {
								Text("Host Default")
							}
						}
						ForEach(bitrates, id: \.self) { bitrate in
							Button(action: {
								changeBitRate(bitrate: bitrate)
							}) {
								if bitrate == settingsStore.bitrate {
									Label { Text(localizedFormat("%d Mbps", bitrate)) } icon: { Image(systemName: "checkmark") }
								} else {
									Text(localizedFormat("%d Mbps", bitrate))
								}
							}
						}
					} label: {
						sessionRow("Bitrate", "speedometer", settingsStore.bitrate == 0 ? localizedString("Auto") : localizedFormat("%d Mbps", settingsStore.bitrate), picker: true)
					}
					if DataManager.model.displayConfigs.count > 1 {
						Menu {
							Button("Auto") {
								changeDisplay(displayId: "none")
							}
							ForEach(DataManager.model.displayConfigs, id: \.self) { config in
								Button("\(config.name) \(config.adapterName)") {
									changeDisplay(displayId: config.id)
								}
							}
						} label: {
							sessionRow("Switch Display", "rectangle.on.rectangle", picker: true)
						}
					}

					Button(action: toggleConstantFps) {
						sessionRow("Constant Frame Rate", "metronome", localizedString(dataModel.constantFps ? "ON" : "OFF"))
					}
					Button(action: toggleZoom) {
						sessionRow("Pinch to Zoom", "arrow.up.left.and.arrow.down.right", localizedString(zoomEnabled ? "ON" : "OFF"))
					}
					Button(action: toggleTouchMode) {
						sessionRow("Touch Mode", "hand.tap", localizedString(settingsStore.cursorMode == .direct ? "Direct" : "Touchpad"))
					}
					Button(action: openSettings) {
						sessionRow("Settings", "gearshape")
					}
				}
				.background(GeometryReader { proxy in
					Color.clear.preference(key: MenuRowsHeightKey.self, value: proxy.size.height)
				})
			}
			.frame(maxHeight: menuRowsHeight)
			.onPreferenceChange(MenuRowsHeightKey.self) { menuRowsHeight = $0 }
			Divider().background(Color.white.opacity(0.25))
			Button(action: { disconnect() }) {
				Label("Disconnect", systemImage: "power")
					.font(.headline)
					.foregroundColor(Color(red: 1, green: 0.48, blue: 0.46))
					.frame(maxWidth: .infinity, minHeight: menuRowHeight)
					.contentShape(Rectangle())
			}
		}
		.padding(8)
		.frame(maxWidth: menuWidth)
		.background(Color.streamInk.opacity(0.97))
		.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
		.overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.14)))
		.shadow(color: .black.opacity(0.32), radius: 14, y: 6)
		.padding(.horizontal)
	}

	var overlayTitle: String {
		if waitingForNetwork {
			return localizedString("No network connection")
		}
		if !isReconnecting {
			return localizedString("Connection lost...")
		}
		if waitingForStream {
			return localizedString("Reconnected, waiting for the stream...")
		}
		return ParsecBackgroundManager.shared.lastHostname.map { localizedFormat("Reconnecting to %@...", $0) } ?? localizedString("Reconnecting...")
	}

	func post() {
		ParsecBackgroundManager.shared.streamMuted = muted
		ParsecBackgroundManager.shared.onRendererFallback = { [self] in
			ParsecBackgroundManager.shared.reconnectPending = true
			disconnect()
		}
		ParsecBackgroundManager.shared.onShouldDisconnect = {
			NotificationCenter.default.post(name: NSNotification.Name("ParsecBackgroundDisconnect"), object: nil)
		}
		ParsecBackgroundManager.shared.onEndedInBackground = { [self] in
			ParsecBackgroundManager.shared.onNextFrame = nil
			waitingForStream = false
			if showDCAlert || waitingForNetwork { return }
			isReconnecting = true
		}
		ParsecBackgroundManager.shared.onResumeEndedSession = { [self] in
			if showDCAlert || waitingForNetwork { return }
			guard let peerId = ParsecBackgroundManager.shared.lastPeerId else { return }
			appNote("[reconnect] back from the background, reconnecting")
			reconnectTo(peerId)
			ParsecBackgroundManager.shared.reconnectAttempts = 1
		}
		if #available(iOS 15.0, *) {
			PictureInPictureManager.shared.onPiPStopped = { [self] in
				if UIApplication.shared.applicationState != .active {
					ParsecBackgroundManager.shared.pauseInBackground(hold: UIApplication.shared.applicationState == .background)
				} else {
					if ParsecBackgroundManager.shared.isReconnecting {
						return
					}
					// Check actual Parsec status — timers don't reliably fire in background
					var pcs = ParsecClientStatus()
					let currentStatus = CParsec.getStatusEx(&pcs)
					if currentStatus != PARSEC_OK || ParsecBackgroundManager.shared.isMarkedForReconnect {
						CParsec.disconnect()
						try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
						ParsecBackgroundManager.shared.markForReconnect()
						DispatchQueue.main.async {
							self.disconnect(isBackgroundDisconnect: true)
						}
					}
				}
			}
			PictureInPictureManager.shared.onPiPStartFailed = {
				if UIApplication.shared.applicationState != .active {
					ParsecBackgroundManager.shared.pauseInBackground(hold: UIApplication.shared.applicationState == .background)
				}
			}
		}

		CParsec.applyConfig()
		CParsec.setMuted(muted)
		if muted { CParsec.pause(video: false, audio: true) }
		parsecViewController.setZoomEnabled(zoomEnabled)

		DataManager.model.constantFps = SettingsHandler.constantFps

		let screenSize = parsecViewController.streamViewportFrame(in: parsecViewController.view.bounds).size
		let scaleFactor = UIScreen.main.nativeScale
		ParsecResolution.updateClientResolution(width: Int(screenSize.width * scaleFactor), height: Int(screenSize.height * scaleFactor))

		ParsecView.getHostUserData()

		hideOverlay = SettingsHandler.noOverlay
		hideKeyboardButton = !SettingsHandler.showKeyboardButton
		koreanKeyboard = SettingsHandler.koreanKeyboard
		parsecViewController.updateMenuEdgeSwipe(menuHidden: hideOverlay)
		offerHint()

		let overlayHidden = $hideOverlay
		let keyboardButtonHidden = $hideKeyboardButton
		let menuShown = $showMenu
		parsecViewController.onMenuEdgeSwipe = {
			overlayHidden.wrappedValue = false
			keyboardButtonHidden.wrappedValue = !SettingsHandler.showKeyboardButton
			menuShown.wrappedValue = true
			ParsecView.getHostUserData()
		}

        let keyboardShown = $showKeyboard
        parsecViewController.onKeyboardVisibilityChanged = { visible in
            keyboardShown.wrappedValue = visible
        }
		let hint = $hint
		let panHintShown = $keyboardPanHintShown
		parsecViewController.onKeyboardCoversPicture = {
			guard !panHintShown.wrappedValue else { return }
			panHintShown.wrappedValue = true
			withAnimation { hint.wrappedValue = localizedString("Part of the screen is under the keyboard\nDrag ↕︎ to move it into view") }
			DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
				withAnimation { hint.wrappedValue = nil }
			}
		}

		parsecViewController.onPointerNotCaptured = {
			withAnimation { hint.wrappedValue = localizedString("The mouse is not captured\nUse the app full screen, with no app in Slide Over") }
			DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
				withAnimation { hint.wrappedValue = nil }
			}
		}

		parsecViewController.setKeyboardVisible(showKeyboard)
	}

	func openSettings() {
		decoderAtOpen = SettingsHandler.decoder
		fpsAtOpen = SettingsHandler.preferredFramesPerSecond
		pipAtOpen = SettingsHandler.enablePiP
		resolutionAtOpen = SettingsHandler.resolution
		bitrateAtOpen = SettingsHandler.bitrate
		showMenu = false
		if showKeyboard { toggleKeyboard() }
		withAnimation(.easeInOut(duration: 0.24)) { showSettings = true }
	}

	func applyStreamSettings() {
		zoomEnabled = SettingsHandler.zoomEnabled
		parsecViewController.setZoomEnabled(zoomEnabled)
		parsecViewController.updatePanHandle()
		parsecViewController.positionCursorOverlay()
		hideOverlay = SettingsHandler.noOverlay
		hideKeyboardButton = !SettingsHandler.showKeyboardButton
		koreanKeyboard = SettingsHandler.koreanKeyboard
		parsecViewController.applyKoreanKeyboardSetting()
		parsecViewController.updateMenuEdgeSwipe(menuHidden: hideOverlay)
		offerHint()
		if SettingsHandler.clipboardSync { ClipboardSync.shared.start() } else { ClipboardSync.shared.stop() }

		var hostConfigChanged = false
		if SettingsHandler.resolution != resolutionAtOpen {
			DataManager.model.resolutionX = SettingsHandler.resolution.width
			DataManager.model.resolutionY = SettingsHandler.resolution.height
			hostConfigChanged = true
		}
		if SettingsHandler.constantFps != DataManager.model.constantFps {
			DataManager.model.constantFps = SettingsHandler.constantFps
			hostConfigChanged = true
		}
		if SettingsHandler.preferredFramesPerSecond != fpsAtOpen {
			hostConfigChanged = true
		}
		if hostConfigChanged { CParsec.updateHostVideoConfig() }
		if SettingsHandler.bitrate != bitrateAtOpen { applyBitrate() }
		if SettingsHandler.preferredFramesPerSecond != fpsAtOpen { parsecViewController.applyFrameRate() }
		if SettingsHandler.enablePiP != pipAtOpen {
			ParsecBackgroundManager.shared.reconnectPending = true
			disconnect()
		} else if SettingsHandler.decoder != decoderAtOpen {
			reconnectToApply()
		}
	}

	func reconnectToApply() {
		guard let peerId = ParsecBackgroundManager.shared.lastPeerId else { return }
		appNote("[reconnect] to apply settings")
		reconnectTo(peerId)
	}

	func reconnectTo(_ peerId: String) {
		isReconnecting = true
		ParsecBackgroundManager.shared.reconnectAttempts = 0
		parsecViewController.resetKeyState()
		CParsec.reconnect(peerId)
		ParsecBackgroundManager.shared.reconnectStartTime = Date()
	}

	func disableOverlay() {
		hideOverlay = true
		hideKeyboardButton = true
		showMenu = false
		parsecViewController.updateMenuEdgeSwipe(menuHidden: true)
		offerHint(always: true)
	}

	func offerHint(always: Bool = false) {
		let menu = hideOverlay && (always || !menuSwipeHintShown)
		let keyboard = hideKeyboardButton && (always || !keyboardHintShown)
		guard menu || keyboard else { return }
		if menu { menuSwipeHintShown = true }
		if keyboard { keyboardHintShown = true }
		let text = [menu ? localizedString("Swipe from the left edge for the menu") : nil, keyboard ? localizedString("Tap with three fingers to show or hide the keyboard") : nil].compactMap { $0 }.joined(separator: "\n")
		withAnimation { hint = text }
		DispatchQueue.main.asyncAfter(deadline: .now() + (menu && keyboard ? 6 : 4)) {
			withAnimation { hint = nil }
		}
	}

	func toggleMute() {
		muted.toggle()
		ParsecBackgroundManager.shared.streamMuted = muted
		CParsec.setMuted(muted)
		if muted {
			CParsec.pause(video: false, audio: true)
		} else {
			CParsec.resume()
		}
	}

		/*func genDisplaySheet() -> ActionSheet
	{
		let len:Int = 16
		var outputs = [ParsecOutput?](repeating:nil, count:len)
		ParsecGetOutputs(&outputs, UInt32(len))
		print("Listing \(outputs.count) displays")

		func getDeviceName(_ output:ParsecOutput) -> String
		{
			return withUnsafePointer(to:output.device)
			{
				$0.withMemoryRebound(to: UInt8.self, capacity:MemoryLayout.size(ofValue:$0))
				{
					String(cString:$0)
				}
			}
		}

		let buttons = outputs.enumerated().map
		{ i, output in
			Alert.Button.default(Text("\(i) - \(getDeviceName(output))"), action:{print("Selected device \(i)")})
		}
		return ActionSheet(title: Text("Select a Display:"), buttons:buttons + [Alert.Button.cancel()])
	}*/

	func disconnect(isBackgroundDisconnect: Bool = false) {
		appNote(isBackgroundDisconnect ? "[stream] disconnect in the background" : "[stream] disconnect")
		parsecViewController.setKeyboardVisible(false)
		if !isBackgroundDisconnect {
			ParsecBackgroundManager.shared.endSession()
		}
		ParsecBackgroundManager.shared.onResumeEndedSession = nil
		ParsecBackgroundManager.shared.onEndedInBackground = nil
		ParsecBackgroundManager.shared.onRendererFallback = nil
		ParsecBackgroundManager.shared.onNextFrame = nil
		ParsecBackgroundManager.shared.glkViewController?.isPaused = true

		if #available(iOS 15.0, *) {
			PictureInPictureManager.shared.teardown()
		}

		CParsec.sendReleaseMessage()
		CParsec.disconnect()
		DataManager.model.output = "none"
		self.parsecViewController.glkView.cleanUp()
		DispatchQueue.main.async {
			CParsec.drawRate = 0
			CParsec.renderStats = ""
		}

		parsecViewController.scrollView.zoomScale = 1.0
		parsecViewController.scrollView.contentOffset = .zero

		if let c = controller {
			c.setView(.main)
		}
	}

	func changeResolution(res: ParsecResolution) {
        SettingsHandler.resolution = res
		DispatchQueue.main.async {
			DataManager.model.resolutionX = res.width
			DataManager.model.resolutionY = res.height
			CParsec.updateHostVideoConfig()
		}
	}

	func changeBitRate(bitrate: Int) {
		SettingsHandler.bitrate = bitrate
		applyBitrate()
	}

	func applyBitrate() {
		let target = SettingsHandler.bitrate > 0 ? SettingsHandler.bitrate : DataManager.model.hostDefaultBitrate
		guard target > 0, target != DataManager.model.bitrate else { return }
		DataManager.model.bitrate = target
		CParsec.updateHostVideoConfig()
	}

	func toggleConstantFps() {
		DispatchQueue.main.async {
			DataManager.model.constantFps.toggle()
			CParsec.updateHostVideoConfig()
			SettingsHandler.constantFps = DataManager.model.constantFps
		}
	}

	func toggleKeyboard() {
		DispatchQueue.main.async {
			showKeyboard.toggle()
			parsecViewController.setKeyboardVisible(showKeyboard)
		}
	}

	func toggleZoom() {
		DispatchQueue.main.async {
			zoomEnabled.toggle()
			parsecViewController.setZoomEnabled(zoomEnabled)
			SettingsHandler.zoomEnabled = zoomEnabled
		}
	}

	func toggleTouchMode() {
		DispatchQueue.main.async {
			SettingsHandler.cursorMode = SettingsHandler.cursorMode == .direct ? .touchpad : .direct
			parsecViewController.updatePanHandle()
		}
	}

	func changeDisplay(displayId: String) {
		DispatchQueue.main.async {
			DataManager.model.output = displayId
			CParsec.updateHostVideoConfig()
		}
	}

	static func getHostUserData() {
		let data = Data()
		CParsec.sendUserData(type: .getVideoConfig, message: data)
		CParsec.sendUserData(type: .getAdapterInfo, message: data)
	}

}

// from https://github.com/utmapp/UTM/blob/117e3a962f2f46f7d847632d65fa7a85a2bb0cfa/Platform/iOS/VMWindowView.swift#L314
private extension View {
	func prefersPersistentSystemOverlaysHidden() -> some View {
		if #available(iOS 16, *) {
			return self.persistentSystemOverlays(.hidden)
		} else {
			return self
		}
	}
}

private extension Color {
	static let streamAccent = Color(red: 0.82, green: 0.63, blue: 1)
	static let streamInk = Color(red: 0.052, green: 0.038, blue: 0.10)
	static let streamSurface = Color(red: 0.122, green: 0.094, blue: 0.20)
}
