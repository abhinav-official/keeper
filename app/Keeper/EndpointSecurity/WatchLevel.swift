import Foundation

enum WatchLevel: String, Equatable, Sendable {
    case levelB_FSEvents
    case levelC_EndpointSecurity

    var displayName: String {
        switch self {
        case .levelB_FSEvents: return "Level B (FSEvents)"
        case .levelC_EndpointSecurity: return "Level C (Endpoint Security)"
        }
    }
}

/// Runtime C activation checks. C is active only when ALL are true.
/// Any missing/false check means B. No fake approval state.
struct EndpointSecurityActivationState: Equatable, Sendable {
    var extensionInstalled: Bool
    var userApproved: Bool
    var fullDiskAccessGranted: Bool
    var esClientStarted: Bool
    var esClientError: String?

    init(
        extensionInstalled: Bool = false,
        userApproved: Bool = false,
        fullDiskAccessGranted: Bool = false,
        esClientStarted: Bool = false,
        esClientError: String? = nil
    ) {
        self.extensionInstalled = extensionInstalled
        self.userApproved = userApproved
        self.fullDiskAccessGranted = fullDiskAccessGranted
        self.esClientStarted = esClientStarted
        self.esClientError = esClientError
    }

    var canUseLevelC: Bool {
        extensionInstalled && userApproved && fullDiskAccessGranted && esClientStarted && esClientError == nil
    }

    var activeLevel: WatchLevel {
        canUseLevelC ? .levelC_EndpointSecurity : .levelB_FSEvents
    }
}

struct WatchLevelStatus: Equatable, Sendable {
    let activation: EndpointSecurityActivationState
    let appleEntitlementApproved: Bool? // nil = unknown/not claimed; true only from explicit external confirmation

    init(activation: EndpointSecurityActivationState = EndpointSecurityActivationState(), appleEntitlementApproved: Bool? = nil) {
        self.activation = activation
        self.appleEntitlementApproved = appleEntitlementApproved
    }

    var activeLevel: WatchLevel { activation.activeLevel }

    /// Small status line (plain). Never claims Apple approval.
    var statusLine: String {
        switch activeLevel {
        case .levelC_EndpointSecurity:
            return "Watch level: Level C (Endpoint Security). Writing app names are recorded when macOS gives them."
        case .levelB_FSEvents:
            return "Watch level: Level B (FSEvents). Writing app name is not recorded at level B."
        }
    }

    var appNameLimitRowText: String {
        switch activeLevel {
        case .levelC_EndpointSecurity:
            return "Some changes may not include an app name when macOS does not give a usable process name."
        case .levelB_FSEvents:
            return "When Keeper is at level B, the writing app name is not recorded."
        }
    }
}
