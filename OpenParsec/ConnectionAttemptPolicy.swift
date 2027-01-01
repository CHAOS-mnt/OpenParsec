import Foundation

struct ConnectionAttemptPolicy {
	private(set) var activePolls = 0
	static let timeoutPolls = 30

	mutating func tick(isActive: Bool) -> Bool {
		guard isActive else { return false }
		activePolls += 1
		return true
	}

	var timedOut: Bool { activePolls >= Self.timeoutPolls }

	static func shouldRetry(isPeerFailure: Bool, alreadyRetried: Bool) -> Bool {
		isPeerFailure && !alreadyRetried
	}
}

struct ConnectAttempt {
	let hostname: String
	let retried: Bool
	let startedAt = Date()
	var polls = 0
	var approvalPolls = 0
	var policy = ConnectionAttemptPolicy()

	var waitingForApproval: Bool { approvalPolls > 0 }
}

struct ReconnectCount {
	enum Next { case wait, retry, giveUp }

	private(set) var attempts = 0
	private(set) var startedAt = Date()

	mutating func reset() {
		attempts = 0
	}

	mutating func start(attempt: Int? = nil) {
		if let attempt { attempts = attempt }
		startedAt = Date()
	}

	func running(within seconds: TimeInterval) -> Bool {
		Date().timeIntervalSince(startedAt) < seconds
	}

	mutating func next() -> Next {
		guard attempts < 3 else {
			attempts = 0
			return .giveUp
		}
		let gap: TimeInterval = attempts == 0 ? 0 : attempts == 1 ? 2 : 5
		if running(within: gap) { return .wait }
		attempts += 1
		return .retry
	}
}
