import SwiftUI
import ParsecSDK

struct MainView: View {
	var controller: ContentView?

	@State private var page: Page = .hosts

	// Host page vars
	@State var hostCountStr: String = localizedFormat("%d hosts", 0)
	@State var refreshTime: String = ""

	@State var hosts: [IdentifiableHostInfo] = []
	private static var lastHosts: [IdentifiableHostInfo] = []
	private static var lastRefreshTime = ""

	// Friend page vars
	@State var friendCountStr: String = localizedFormat("%d friends", 0)

	@State var userInfo: IdentifiableUserInfo?
	@State var friends: [IdentifiableUserInfo] = []

	// Global vars
	@State var showBaseAlert: Bool = false
	@State var baseAlertText: String = ""

	@State var showLogoutAlert: Bool = false

	@State var attempt: ConnectAttempt?
	@State var pollTimer: Timer?
	@State private var showConnectionHelp = false

	@State var isRefreshing: Bool = false
	@State var refreshError: String?

	@State var inSettings: Bool = false
	@State var sessionExpired: Bool = false

	@State private var lastHostShown: String?

	var busy: Bool {
		attempt != nil || inSettings
	}

	init(_ controller: ContentView?) {
		self.controller = controller
	}

	var body: some View {
		ZStack {
			// Background
			Rectangle()
				.fill(Color("BackgroundTab"))
				.edgesIgnoringSafeArea(.all)
			Rectangle()
				.fill(Color("BackgroundGray"))
				.padding(.vertical, 52)

			// Main controls
			VStack {
				// Navigation controls
				HStack {
					Button(action: { showLogoutAlert = true }, label: { Image("SymbolExit").scaleEffect(x: -1) })
						.padding()
						.alert(isPresented: $showLogoutAlert) {
							Alert(title: Text("Are you sure you want to logout?"), primaryButton: .destructive(Text("Logout"), action: logout), secondaryButton: .cancel(Text("Cancel")))
						}
//					Button(action: {
//						if let c = controller
//						{
//							c.setView(.test)
//
//						}
//						
//					}, label: {
//						Text("Show TestView")
//					})

					Spacer()
					HStack {
						if page == .hosts {
							// Probably not the best solution for equal spacing, but I don't know how to do math properly in SwiftUI. Please send me an issue if you have a better solution.
							Image(systemName: "arrow.clockwise")
								.padding(4)
								.opacity(0)

							Text(hostCountStr)
								.multilineTextAlignment(.center)
								.foregroundColor(Color("Foreground"))
								.font(.system(size: 20, weight: .medium))
							Button(action: refreshHosts, label: { Image(systemName: "arrow.clockwise") })
								.padding(4)
								.disabled(isRefreshing)
								.opacity(isRefreshing ? 0.4 : 1)
						} else if page == .friends {
							Text(friendCountStr)
								.multilineTextAlignment(.center)
								.foregroundColor(Color("Foreground"))
								.font(.system(size: 20, weight: .medium))
						}
					}
					Spacer()
					Button(action: { withAnimation(.easeInOut(duration: 0.24)) { inSettings = true } }, label: { Image(systemName: "gear") })
						.padding()
				}
				.foregroundColor(Color("AccentColor"))
				.background(Color("BackgroundTab")
					.frame(height: 52)
					.shadow(color: Color("Shading"), radius: 4, y: 6)
					.mask(Rectangle().frame(height: 80).offset(y: 50))
				)
				.zIndex(1)

				ZStack {
					// Hosts page
					ScrollView(.vertical) {
						VStack {
							if sessionExpired {
								HStack {
									Text("Your Parsec session expired")
										.foregroundColor(Color("Foreground"))
									Spacer()
									Button(action: logout) {
										Text("Sign In")
											.fontWeight(.semibold)
											.foregroundColor(Color("AccentColor"))
											.frame(minWidth: 44, minHeight: 44)
											.contentShape(Rectangle())
									}
								}
								.padding(.horizontal, 12)
								.padding(.vertical, 2)
								.background(Rectangle().fill(Color("BackgroundPrompt")))
								.cornerRadius(8)
								.frame(maxWidth: 400)
								.padding(.horizontal)
							}
							if let refreshError = refreshError {
								HStack {
									Text(refreshError)
										.foregroundColor(Color("Foreground"))
									Spacer()
									Button(action: refreshHosts) {
										Text("Retry")
											.fontWeight(.semibold)
											.foregroundColor(Color("AccentColor"))
											.frame(minWidth: 44, minHeight: 44)
											.contentShape(Rectangle())
									}
								}
								.padding(.horizontal, 12)
								.padding(.vertical, 2)
								.background(Rectangle().fill(Color("BackgroundPrompt")))
								.cornerRadius(8)
								.frame(maxWidth: 400)
								.padding(.horizontal)
							}
							if isRefreshing {
								HStack(spacing: 8) {
									ActivityIndicator(isAnimating: $isRefreshing, style: .medium, tint: UIColor(named: "Foreground") ?? .white)
										.frame(width: 20, height: 20)
									Text("Refreshing hosts...")
										.foregroundColor(Color("Foreground"))
								}
							} else if !refreshTime.isEmpty {
								Text(refreshTime)
									.multilineTextAlignment(.center)
									.opacity(0.5)
							}
							if let lastHost = lastHostShown, attempt == nil {
								VStack(spacing: 0) {
									HStack {
										VStack(alignment: .leading, spacing: 4) {
											Text("Last connected")
												.font(.system(size: 12))
												.opacity(0.5)
											Text(lastHost)
												.font(.system(size: 16, weight: .medium))
										}
										Spacer()
										Button(action: reconnectLastHost) {
											Text("Reconnect")
												.lineLimit(1)
												.fixedSize()
												.foregroundColor(.white)
												.padding(.horizontal, 16)
												.frame(minHeight: 44)
												.background(Color("AccentColor"))
												.cornerRadius(8)
										}
										Button(action: clearLastHost) {
											Image(systemName: "xmark")
												.foregroundColor(Color("Foreground"))
												.opacity(0.5)
												.frame(width: 44, height: 44)
												.contentShape(Rectangle())
										}
									}
									.padding()
									HStack {
										Toggle("Reconnect on app launch", isOn: Binding(
											get: { SettingsHandler.autoConnectOnLaunch },
											set: { SettingsHandler.autoConnectOnLaunch = $0 }
										))
										.font(.system(size: 13))
										.opacity(0.7)
									}
									.padding(.horizontal)
									.padding(.bottom, 10)
								}
								.frame(maxWidth: 400)
								.background(Rectangle().fill(Color("BackgroundCard")))
								.cornerRadius(8)
							}
							ForEach(hosts) { i in
								ZStack {
									VStack {
										URLImage(url: URL(string: "https://parsecusercontent.com/cors-resize-image/w=64,h=64,fit=crop,background=white,q=90,f=jpeg/avatars/\(String(i.user.id))/avatar"),
												output:
												{
													$0
														.resizable()
														.aspectRatio(contentMode: .fit)
														.frame(width: 64, height: 64)
														.cornerRadius(8)
												},
												placeholder:
												{
													Image("IconTransparent")
														.resizable()
														.aspectRatio(contentMode: .fit)
														.frame(width: 64, height: 64)
														.background(Rectangle().fill(Color("BackgroundPrompt")))
														.cornerRadius(8)
												})
										Text(i.hostname)
											.font(.system(size: 20, weight: .medium))
											.multilineTextAlignment(.center)
										Text("\(i.user.name)#\(String(i.user.id))")
											.font(.system(size: 16, weight: .medium))
											.multilineTextAlignment(.center)
											.opacity(0.5)
										Button(action: { connectTo(i) }) {
											Text("Connect")
												.lineLimit(1)
												.fixedSize()
												.foregroundColor(.white)
												.padding(.horizontal, 28)
												.frame(minHeight: 44)
												.background(Color("AccentColor"))
												.cornerRadius(8)
										}
									}

									if i.connections > 0 {
										VStack {
											HStack {
												Image(systemName: "person.fill")
												Text(String(i.connections))
													.font(.system(size: 16, weight: .medium))
												Spacer()
											}
											Spacer()
										}
									}
								}
								.padding()
								.frame(maxWidth: 400)
								.background(Rectangle().fill(Color("BackgroundCard")))
								.cornerRadius(8)
								.contextMenu {
									Button(action: { UIPasteboard.general.string = i.hostname }) {
										Label("Copy Name", systemImage: "doc.on.doc")
									}
								}
							}
						}
						.padding()
						.frame(maxWidth: .infinity)
					}
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.background(Color("BackgroundGray"))
					.contentShape(Rectangle())
					.zIndex(page == .hosts ? 0 : -1)
					.disabled(page != .hosts)
					.opacity(page == .hosts ? 1 : 0)

					// Friends page
					ScrollView(.vertical) {
						VStack {
							if let user = userInfo {
								Text("You")
									.multilineTextAlignment(.center)
									.opacity(0.5)
								HStack {
									URLImage(url: URL(string: "https://parsecusercontent.com/cors-resize-image/w=48,h=48,fit=crop,background=white,q=90,f=jpeg/avatars/\(String(user.id))/avatar"),
										output:
										{
											$0
												.resizable()
												.aspectRatio(contentMode: .fit)
												.frame(width: 48, height: 48)
												.cornerRadius(6)
										},
										placeholder:
										{
											Image("IconTransparent")
												.resizable()
												.aspectRatio(contentMode: .fit)
												.frame(width: 48, height: 48)
												.background(Rectangle().fill(Color("BackgroundPrompt")))
												.cornerRadius(6)
										})
									Text("\(user.username)#\(String(user.id))")
										.font(.system(size: 16, weight: .medium))
										.multilineTextAlignment(.center)
									Spacer()
								}
								.padding(8)
								.background(Color("BackgroundCard"))
								.cornerRadius(12)
							}
							if friends.count > 0 {
								Text("Friends")
									.multilineTextAlignment(.center)
									.opacity(0.5)
								ForEach(friends) { i in
									HStack {
										URLImage(url: URL(string: "https://parsecusercontent.com/cors-resize-image/w=48,h=48,fit=crop,background=white,q=90,f=jpeg/avatars/\(String(i.id))/avatar"),
											output:
											{
												$0
													.resizable()
													.aspectRatio(contentMode: .fit)
													.frame(width: 48, height: 48)
													.cornerRadius(6)
											},
											placeholder:
											{
												Image("IconTransparent")
													.resizable()
													.aspectRatio(contentMode: .fit)
													.frame(width: 48, height: 48)
													.background(Rectangle().fill(Color("BackgroundPrompt")))
													.cornerRadius(6)
											})
										Text("\(i.username)#\(String(i.id))")
											.font(.system(size: 16, weight: .medium))
											.multilineTextAlignment(.center)
										Spacer()
//										Button(action:{ }, label:{ Image(systemName:"ellipsis.circle.fill") })
//											.font(.system(size:20))
//											.foregroundColor(Color("AccentColor"))
//											.padding(8)
									}
									.padding(8)
									.background(Color("BackgroundCard"))
									.cornerRadius(12)
								}
							}
						}
						.padding()
					}
					.zIndex(page == .friends ? 0 : -1)
					.disabled(page != .friends)
					.opacity(page == .friends ? 1 : 0)
				}
				.padding(.top, -8)
				.frame(maxWidth: .infinity)
				.alert(isPresented: $showBaseAlert) {
					if showConnectionHelp {
						return Alert(title: Text("Connection failed"), message: Text(baseAlertText),
							primaryButton: .default(Text("Open App Settings"), action: {
								if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
							}), secondaryButton: .cancel(Text("OK")))
					}
					return Alert(title: Text(baseAlertText))
				}

				// Page controls
				HStack {
					Spacer()
					Button(action: { page = .hosts }, label:
					{
						VStack {
							Image(systemName: "desktopcomputer")
							Text("Hosts")
						}
					})
					.foregroundColor(Color(page == .hosts ? "AccentColor" : "ForegroundInactive"))
					.disabled(page == .hosts)
					Spacer()
					Button(action: { page = .friends }, label:
					{
						VStack {
							Image(systemName: "person.2.fill")
							Text("Friends")
						}
					})
					.foregroundColor(Color(page == .friends ? "AccentColor" : "ForegroundInactive"))
					.disabled(page == .friends)
					Spacer()
				}
				.padding([.leading, .bottom, .trailing], 4)
				.background(Color("BackgroundTab")
					.padding(.top, -8)
					.shadow(color: Color("Shading"), radius: 4, y: -2)
					.mask(Rectangle().frame(height: 80).offset(y: -50))
				)
				.zIndex(1)
			}
			.onAppear(perform: initView)
			.onDisappear {
				pollTimer?.invalidate()
				ParsecBackgroundManager.shared.onShortcutReconnect = nil
			}
			.disabled(busy) // disable view if busy

			// Settings screen
			SettingsView(visible: $inSettings)

			// Loading elements
			if let attempt {
				VStack(spacing: 12) {
					ActivityIndicator(isAnimating: .constant(true), style: .large, tint: .white)
					Text(attempt.waitingForApproval ? localizedFormat("Waiting for %@ to approve you...", attempt.hostname) : attempt.retried ? localizedFormat("%@ didn't answer, trying again...", attempt.hostname) : localizedFormat("Requesting connection to %@...", attempt.hostname))
						.font(.system(size: 16, weight: .medium))
						.foregroundColor(.white)
						.multilineTextAlignment(.center)
						.padding(.horizontal)
					Button(action: cancelConnection) {
						Text("Cancel")
							.font(.system(size: 15, weight: .semibold))
							.foregroundColor(.white)
							.padding(.horizontal, 20)
							.frame(minHeight: 44)
							.background(Color.white.opacity(0.2))
							.cornerRadius(8)
					}
					.padding(.top, 4)
					if SettingsHandler.showConnectionLog {
						ConnectionLogPanel()
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.background(Color.black.opacity(0.85).edgesIgnoringSafeArea(.all))
			}
		}
		.foregroundColor(Color("Foreground"))
	}

	func initView() {
		lastHostShown = ParsecBackgroundManager.shared.lastPeerId != nil ? ParsecBackgroundManager.shared.lastHostname : nil
		if hosts.isEmpty && !MainView.lastHosts.isEmpty {
			hosts = MainView.lastHosts
			hostCountStr = hostCountText(hosts.count)
			refreshTime = MainView.lastRefreshTime
		}
		refreshHosts()
		refreshSelf()
		refreshFriends()

		ParsecBackgroundManager.shared.onShouldReconnect = { peerId in
			if let host = hosts.first(where: { $0.id == peerId }) {
				connectTo(host)
			} else {
				refreshHosts()
			}
		}

		NetworkWatcher.shared.onReturn = {
			guard NetworkHandler.clinfo != nil, !ParsecBackgroundManager.shared.hasActiveConnection else { return }
			refreshHosts()
			refreshFriends()
		}
		NetworkWatcher.shared.start()

		ParsecBackgroundManager.shared.onShortcutReconnect = {
			if attempt == nil { reconnectLastHost() }
		}
		let pending = ParsecBackgroundManager.shared.reconnectPending
		ParsecBackgroundManager.shared.reconnectPending = false

		NetworkWatcher.shared.whenKnown {
			if (SettingsHandler.autoConnectOnLaunch && ParsecBackgroundManager.shared.resumeOnLaunch || pending) && attempt == nil && !ParsecBackgroundManager.shared.hasActiveConnection, ParsecBackgroundManager.shared.lastPeerId != nil {
				reconnectLastHost()
			}
		}
	}

	func reconnectLastHost() {
		guard let peerId = ParsecBackgroundManager.shared.lastPeerId else { return }
		let hostname = ParsecBackgroundManager.shared.lastHostname ?? peerId
		let user = UserInfo(id: 0, name: "", warp: false, team_id: "")
		let stub = IdentifiableHostInfo(id: peerId, hostname: hostname, user: user, connections: 0)
		appNote(hosts.isEmpty ? "[connect] last host from the saved id, host list not loaded yet" : "[connect] last host from the saved id, host list loaded")
		connectTo(stub)
	}

	func clearLastHost() {
		ParsecBackgroundManager.shared.disableAutoReconnect()
		lastHostShown = nil
	}

	func refreshHosts() {
		guard !isRefreshing else { return }
		withAnimation {
			isRefreshing = true

			let clinfo = NetworkHandler.clinfo
			if clinfo == nil {
				isRefreshing = false
				sessionExpired = true
				return
			}

			let apiURL = URL(string: "https://kessel-api.parsec.app/v2/hosts?mode=desktop&public=false")!

			var request = URLRequest(url: apiURL)
			request.httpMethod = "GET"
			request.setValue("application/json", forHTTPHeaderField: "Content-Type")
			request.setValue("Bearer \(clinfo!.session_id)", forHTTPHeaderField: "Authorization")
			request.setValue("parsec/150-93b Windows/11 libmatoya/4.0", forHTTPHeaderField: "User-Agent")

			let task = URLSession.shared.dataTask(with: request) { (data, response, _) in
				DispatchQueue.main.async {
					defer { isRefreshing = false }

					if let data = data {
						guard let statusCode = (response as? HTTPURLResponse)?.statusCode else { return }
						if statusCode == 401 {
							refreshError = nil
							sessionExpired = true
							return
						}
						let decoder = JSONDecoder()

						if statusCode == 200 { // 200 OK
							sessionExpired = false
							guard let info: HostInfoList = try? decoder.decode(HostInfoList.self, from: data) else {
								refreshError = localizedString("Couldn't refresh hosts: bad response")
								return
							}
							refreshError = nil
							hosts.removeAll()
							if let datas = info.data {
								datas.forEach { h in
									hosts.append(IdentifiableHostInfo(id: h.peer_id, hostname: h.name, user: h.user, connections: h.players))
								}
							}
							if let lastId = ParsecBackgroundManager.shared.lastPeerId, let current = hosts.first(where: { $0.id == lastId }), current.hostname != ParsecBackgroundManager.shared.lastHostname {
								ParsecBackgroundManager.shared.lastHostname = current.hostname
								if lastHostShown != nil { lastHostShown = current.hostname }
							}

							hostCountStr = hostCountText(hosts.count)

							let formatter = DateFormatter()
							formatter.dateStyle = .short
							formatter.timeStyle = .short
							refreshTime = localizedFormat("Last refreshed at %@", formatter.string(from: Date()))
							MainView.lastHosts = hosts
							MainView.lastRefreshTime = refreshTime
						} else if statusCode == 403, let info: ErrorInfo = try? decoder.decode(ErrorInfo.self, from: data) { // 403 Forbidden
							refreshError = localizedFormat("Couldn't refresh hosts: %@", info.error)
						} else {
							refreshError = localizedFormat("Couldn't refresh hosts (HTTP %d)", statusCode)
						}
					} else {
						refreshError = localizedString("Can't reach Parsec")
					}
				}
			}
			task.resume()
		}
	}

	func hostCountText(_ count: Int) -> String {
		return localizedFormat(count == 1 ? "%d host" : "%d hosts", count)
	}

	func refreshSelf() {
		withAnimation {
			let clinfo = NetworkHandler.clinfo
			if clinfo == nil {
				return
			}

			let apiURL = URL(string: "https://kessel-api.parsec.app/me")!

			var request = URLRequest(url: apiURL)
			request.httpMethod = "GET"
			request.setValue("application/json", forHTTPHeaderField: "Content-Type")
			request.setValue("Bearer \(clinfo!.session_id)", forHTTPHeaderField: "Authorization")
			request.setValue("parsec/150-93b Windows/11 libmatoya/4.0", forHTTPHeaderField: "User-Agent")

			let task = URLSession.shared.dataTask(with: request) { (data, response, _) in
				DispatchQueue.main.async {
					if let data = data {
						guard let statusCode = (response as? HTTPURLResponse)?.statusCode else { return }
						if statusCode == 401 {
							sessionExpired = true
							return
						}
						let decoder = JSONDecoder()

						if statusCode == 200 { // 200 OK
							guard let selfInfo = try? decoder.decode(SelfInfo.self, from: data) else { return }
							userInfo = IdentifiableUserInfo(id: selfInfo.data.id, username: selfInfo.data.name)
						} else {
							guard let info: ErrorInfo = try? decoder.decode(ErrorInfo.self, from: data) else { return }

							baseAlertText = localizedFormat("Error gathering user info: %@", info.error)
							showConnectionHelp = false
							showBaseAlert = true
						}
					}
				}
			}
			task.resume()
		}
	}

	func refreshFriends() {
		withAnimation {
			let clinfo = NetworkHandler.clinfo
			if clinfo == nil {
				return
			}

			let apiURL = URL(string: "https://kessel-api.parsec.app/friendships")!

			var request = URLRequest(url: apiURL)
			request.httpMethod = "GET"
			request.setValue("application/json", forHTTPHeaderField: "Content-Type")
			request.setValue("Bearer \(clinfo!.session_id)", forHTTPHeaderField: "Authorization")
			request.setValue("parsec/150-93b Windows/11 libmatoya/4.0", forHTTPHeaderField: "User-Agent")

			let task = URLSession.shared.dataTask(with: request) { (data, response, _) in
				DispatchQueue.main.async {
					if let data = data {
						guard let statusCode = (response as? HTTPURLResponse)?.statusCode else { return }
						if statusCode == 401 {
							sessionExpired = true
							return
						}
						let decoder = JSONDecoder()

						if statusCode == 200 { // 200 OK
							guard let info: FriendInfoList = try? decoder.decode(FriendInfoList.self, from: data) else { return }
							friends.removeAll()
							if let datas = info.data {
								datas.forEach { f in
									friends.append(IdentifiableUserInfo(id: f.user_id, username: f.user_name))
								}
							}

							friendCountStr = localizedFormat(friends.count == 1 ? "%d friend" : "%d friends", friends.count)
						} else {
							guard let info: ErrorInfo = try? decoder.decode(ErrorInfo.self, from: data) else { return }

							baseAlertText = localizedFormat("Error gathering friends: %@", info.error)
							showConnectionHelp = false
							showBaseAlert = true
						}
					}
				}
			}
			task.resume()
		}
	}

	func connectTo(_ who: IdentifiableHostInfo, retried: Bool = false) {
		showConnectionHelp = false
		if NetworkWatcher.shared.noNetwork {
			appNote("[connect] no network, not trying")
			withAnimation { attempt = nil }
			baseAlertText = localizedString("No network connection")
			showBaseAlert = true
			return
		}

		if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) {
			let scale = window.screen.nativeScale
			ParsecResolution.updateClientResolution(width: Int(window.bounds.width * scale), height: Int(window.bounds.height * scale))
		} else {
			// no key window yet on a launch reconnect, without this it asks the host for 3840x2160
			let screen = UIScreen.main
			let scale = screen.nativeScale
			ParsecResolution.updateClientResolution(width: Int(screen.bounds.width * scale), height: Int(screen.bounds.height * scale))
		}

		pollTimer?.invalidate()
		pollTimer = nil
		CParsec.initialize()
		DataManager.model.reset()
		ParsecBackgroundManager.shared.reconnectCount.reset()
		let next = ConnectAttempt(hostname: who.hostname, retried: retried)
		if retried { attempt = next } else { withAnimation { attempt = next } }

		let status = CParsec.connect(who.id)
		appNote("[connect] started, status %d, network %@", status.rawValue, NetworkWatcher.shared.interfaceDescription)

		// Polling status
		pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
			MainActor.assumeIsolated {
				pollConnect(who)
			}
		}
	}

	func pollConnect(_ who: IdentifiableHostInfo) {
		guard var current = attempt, current.policy.tick(isActive: UIApplication.shared.applicationState == .active) else { return }
		let status = CParsec.getStatus()
		current.polls += 1
		attempt = current

		if let err = CParsec.setupError, err.at > current.startedAt, status == PARSEC_CONNECTING || status == CONNECT_WRN_APPROVAL {
			CParsec.setupError = nil
			appNote("[connect] SDK setup failed after %d polls, retried %@: %@", current.polls, localizedString(current.retried ? "yes" : "no"), err.line)
			retryOrGiveUp(who)
			return
		}

		if status == PARSEC_CONNECTING {
			if current.policy.timedOut { retryOrGiveUp(who) }
			return
		}

		if ConnectionAttemptPolicy.shouldRetry(isPeerFailure: status.isPeerConnectionFailure, alreadyRetried: current.retried) {
			appNote("[connect] retrying peer setup, code %d", status.rawValue)
			retryOrGiveUp(who)
			return
		}

		if status == CONNECT_WRN_APPROVAL {
			let first = !current.waitingForApproval
			if first {
				appNote("[connect] status %d after %d polls, retried %@", status.rawValue, current.polls, localizedString(current.retried ? "yes" : "no"))
				if current.polls >= 20 {
					retryOrGiveUp(who)
					return
				}
			}
			current.approvalPolls += 1
			current.policy = ConnectionAttemptPolicy()
			if first { withAnimation { attempt = current } } else { attempt = current }
			if current.approvalPolls < 60 { return }
		}

		withAnimation { attempt = nil }
		appNote("[connect] result %d", status.rawValue)

		if status == PARSEC_OK {
			ParsecBackgroundManager.shared.connectionDidGoLive(peerId: who.id, hostname: hosts.first(where: { $0.id == who.id })?.hostname ?? who.hostname)
			if let c = controller {
				c.setView(.parsec)
			}
		} else {
			CParsec.disconnect()
			baseAlertText = status.connectionMessage(connecting: true)
			showConnectionHelp = status.isLocalNetworkFailure
			showBaseAlert = true
		}

		pollTimer?.invalidate()
	}

	func retryOrGiveUp(_ who: IdentifiableHostInfo) {
		pollTimer?.invalidate()
		CParsec.disconnect()
		if attempt?.retried == false {
			connectTo(who, retried: true)
			return
		}
		withAnimation { attempt = nil }
		baseAlertText = localizedFormat("%@ didn't answer the connection request", who.hostname)
		showBaseAlert = true
	}

	func cancelConnection() {
		appNote("[connect] cancelled")
		withAnimation { attempt = nil }

		CParsec.disconnect()

		pollTimer?.invalidate()
	}

	func logout() {
		MainView.lastHosts = []
		MainView.lastRefreshTime = ""
		removeFromKeychain(key: GLBDataModel.shared.SessionKeyChainKey)
		NetworkHandler.clinfo = nil
		ParsecBackgroundManager.shared.disableAutoReconnect()
		if let c = controller {
			c.setView(.login)
		}
	}

	func removeFromKeychain(key: String) {
		let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
		let status = SecItemDelete(query as CFDictionary)
		if status == errSecSuccess {
			print("Successfully removed data from keychain.")
		}
	}
}

struct MainView_Previews: PreviewProvider {
	static var previews: some View {
		MainView(nil)
	}
}

struct IdentifiableHostInfo: Identifiable {
	var id: String // Peer ID
	var hostname: String // Computer's Display Name
	var user: UserInfo // User Data
	var connections: Int // User's Connected To This Host
}

struct IdentifiableUserInfo: Identifiable {
	var id: Int // User ID
	var username: String // User Display Name
}

private enum Page {
	case hosts
	case friends
}
