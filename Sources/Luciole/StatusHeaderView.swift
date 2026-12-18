import AppKit
import LucioleCore

/// Native AppKit status header rendered inside the top NSMenuItem.
/// Refreshed strictly on demand in `menuWillOpen` (zero background work when closed).
@MainActor
final class StatusHeaderView: NSView {
    private let haloDot = NSView()
    private let statusDot = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let batteryLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 292, height: 56))
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        wantsLayer = true

        haloDot.wantsLayer = true
        haloDot.layer?.cornerRadius = 7
        haloDot.translatesAutoresizingMaskIntoConstraints = false

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        batteryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        batteryLabel.textColor = .secondaryLabelColor
        batteryLabel.alignment = .right
        batteryLabel.setContentHuggingPriority(.required, for: .horizontal)
        batteryLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        batteryLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(haloDot)
        addSubview(statusDot)
        addSubview(titleLabel)
        addSubview(batteryLabel)
        addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            haloDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            haloDot.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            haloDot.widthAnchor.constraint(equalToConstant: 14),
            haloDot.heightAnchor.constraint(equalToConstant: 14),

            statusDot.centerXAnchor.constraint(equalTo: haloDot.centerXAnchor),
            statusDot.centerYAnchor.constraint(equalTo: haloDot.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),

            titleLabel.leadingAnchor.constraint(equalTo: haloDot.trailingAnchor, constant: 7),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: batteryLabel.leadingAnchor, constant: -8),

            batteryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            batteryLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3)
        ])
    }

    func update(
        mode: LucioleMode,
        snapshot: PowerSnapshot,
        preferences: LuciolePreferences,
        isHelperReady: Bool,
        now: Date = Date()
    ) {
        let dotColor: NSColor
        let showHalo: Bool
        let title: String
        let subtitle: String

        if !isHelperReady {
            dotColor = .systemOrange
            showHalo = true
            title = "Autorisation requise"
            subtitle = "Clique ci-dessous pour activer le contrôle veille"
        } else {
            switch mode {
            case .acAwake:
                if snapshot.powerSource == .ac {
                    dotColor = .systemGreen
                    showHalo = true
                    title = "Éveillé sur secteur"
                    let lockPart = preferences.lockOnLidClose ? "Verrouillage auto" : "Sans verrouillage"
                    subtitle = "Capot fermé : éveillé · \(lockPart)"
                } else {
                    dotColor = .tertiaryLabelColor
                    showHalo = false
                    title = "Veille sur batterie"
                    subtitle = "Capot fermé : dort · \(snapshot.thermalLevel.frenchLabel)"
                }

            case .bagMode(let session):
                dotColor = .systemOrange
                showHalo = true
                if let remaining = session.remainingSeconds(at: now) {
                    title = "Bag Mode · \(DurationFormatter.formatRemaining(remaining))"
                } else {
                    title = "Bag Mode · Illimité"
                }

                if snapshot.powerSource == .ac && !session.hasSeenBattery {
                    subtitle = "Armé · Débranche le câble pour partir"
                } else {
                    subtitle = "Éco · Coupe ≤ \(preferences.bagBatteryFloorPercent) % · \(snapshot.thermalLevel.frenchLabel)"
                }

            case .alwaysSleep:
                dotColor = .systemIndigo
                showHalo = false
                title = "Veille totale"
                subtitle = "Capot fermé : dort même branché"
            }
        }

        statusDot.layer?.backgroundColor = dotColor.cgColor
        haloDot.layer?.backgroundColor = showHalo ? dotColor.withAlphaComponent(0.22).cgColor : NSColor.clear.cgColor
        titleLabel.stringValue = title
        subtitleLabel.stringValue = subtitle

        let bolt = (snapshot.powerSource == .ac) ? "⚡ " : ""
        batteryLabel.stringValue = "\(bolt)\(snapshot.batteryPercent) %"
        if snapshot.powerSource == .battery && snapshot.batteryPercent <= preferences.bagBatteryFloorPercent {
            batteryLabel.textColor = .systemRed
        } else if snapshot.powerSource == .battery && snapshot.batteryPercent <= preferences.bagBatteryFloorPercent + 10 {
            batteryLabel.textColor = .systemOrange
        } else {
            batteryLabel.textColor = .secondaryLabelColor
        }
    }
}
