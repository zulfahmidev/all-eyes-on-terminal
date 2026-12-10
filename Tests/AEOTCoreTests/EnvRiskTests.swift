import Testing
@testable import AEOTCore

@Test func riskyImportNamesAreFlagged() {
    for name in ["PATH", "DYLD_INSERT_LIBRARIES", "NODE_OPTIONS", "GIT_SSH_COMMAND", "npm_config_script_shell", "GIT_CONFIG_COUNT", "BASH_ENV"] {
        #expect(EnvRisk.reason(for: name) != nil, "\(name)")
    }
    for name in ["DATABASE_URL", "API_KEY", "REDIS_HOST", "PORT", "NODE_ENV"] {
        #expect(EnvRisk.reason(for: name) == nil, "\(name)")
    }
}
