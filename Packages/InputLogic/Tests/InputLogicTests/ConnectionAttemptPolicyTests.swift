import Testing
@testable import InputLogic

struct ConnectionAttemptPolicyTests {
	@Test func onlyActivePollsCountTowardsTheTimeout() {
		var policy = ConnectionAttemptPolicy()
		for _ in 0..<100 {
			let counted = policy.tick(isActive: false)
			#expect(!counted)
		}
		#expect(!policy.timedOut)
		for _ in 1..<ConnectionAttemptPolicy.timeoutPolls {
			let counted = policy.tick(isActive: true)
			#expect(counted)
		}
		#expect(!policy.timedOut)
		_ = policy.tick(isActive: true)
		#expect(policy.timedOut)
	}

	@Test func retriesAPeerFailureOnce() {
		#expect(ConnectionAttemptPolicy.shouldRetry(isPeerFailure: true, alreadyRetried: false))
		#expect(!ConnectionAttemptPolicy.shouldRetry(isPeerFailure: true, alreadyRetried: true))
		#expect(!ConnectionAttemptPolicy.shouldRetry(isPeerFailure: false, alreadyRetried: false))
	}
}
