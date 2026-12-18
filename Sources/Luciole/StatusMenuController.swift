import AppKit
import LucioleCore

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let coordinator: LucioleCoordinator
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let headerView = StatusHeaderView()

    init(coordinator: LucioleCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        coordinator.onStateChanged = { [weak self] in
            self?.updateStatusIcon()
        }
        updateStatusIcon()
    }

    func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        button.image = StatusBarIcon.icon(
            mode: coordinator.mode,
            snapshot: coordinator.snapshot,
            isHelperReady: coordinator.isHelperReady
        )
        button.imagePosition = .imageOnly
        button.toolTip = makeTooltip()
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        coordinator.refreshForMenuOpen()
        rebuildMenu()
    }

    // MARK: - Menu Construction

    private func rebuildMenu() {
        menu.removeAllItems()

        // 1. Live Status Header
        headerView.update(
            mode: coordinator.mode,
            snapshot: coordinator.snapshot,
            preferences: coordinator.preferences,
            isHelperReady: coordinator.isHelperReady
        )
        let headerItem = NSMenuItem()
        headerItem.view = headerView
        menu.addItem(headerItem)

        if !coordinator.isHelperReady {
            menu.addItem(.separator())
            let setupItem = makeActionItem(
                title: "Autoriser le contrôle veille…",
                symbol: "key.fill",
                action: #selector(handleInstallHelper)
            )
            menu.addItem(setupItem)
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Mode"))

        // 2. Modes
        let acAwakeItem = makeActionItem(
            title: "Secteur actif",
            symbol: "powerplug.fill",
            action: #selector(handleSelectACAwake),
            checked: coordinator.mode == .acAwake
        )
        acAwakeItem.toolTip = "Reste éveillé capot fermé sur secteur · Dort sur batterie"
        menu.addItem(acAwakeItem)

        // Bag Mode submenu
        let bagTitle: String
        if case .bagMode(let session) = coordinator.mode,
           let remaining = session.remainingSeconds(at: Date()) {
            bagTitle = "Bag Mode (\(DurationFormatter.formatRemaining(remaining)))"
        } else {
            bagTitle = "Bag Mode"
        }
        let bagItem = NSMenuItem(title: bagTitle, action: nil, keyEquivalent: "")
        bagItem.image = symbolImage("backpack.fill")
        bagItem.state = coordinator.mode.isBagMode ? .on : .off
        bagItem.submenu = buildBagModeSubmenu()
        menu.addItem(bagItem)

        let sleepItem = makeActionItem(
            title: "Veille totale",
            symbol: "moon.fill",
            action: #selector(handleSelectAlwaysSleep),
            checked: coordinator.mode == .alwaysSleep
        )
        sleepItem.toolTip = "Dort toujours capot fermé, même branché"
        menu.addItem(sleepItem)

        // 3. Security & Guardrails
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Sécurité"))

        let lockItem = makeActionItem(
            title: "Verrouiller à la fermeture",
            symbol: coordinator.preferences.lockOnLidClose ? "lock.fill" : "lock.open",
            action: #selector(handleToggleLockOnLidClose),
            checked: coordinator.preferences.lockOnLidClose
        )
        lockItem.toolTip = "Verrouille la session macOS quand tu fermes le capot sans mise en veille"
        menu.addItem(lockItem)

        let guardrailsItem = NSMenuItem(title: "Garde-fous Bag Mode", action: nil, keyEquivalent: "")
        guardrailsItem.image = symbolImage("shield.lefthalf.filled")
        guardrailsItem.submenu = buildGuardrailsSubmenu()
        menu.addItem(guardrailsItem)

        // 4. Utilities & App Lifecycle
        menu.addItem(.separator())

        let batterySettings = makeActionItem(
            title: "Réglages Batterie…",
            symbol: "battery.75percent",
            action: #selector(handleOpenBatterySettings)
        )
        menu.addItem(batterySettings)

        if LaunchAtLogin.isSupported {
            let loginItem = makeActionItem(
                title: "Lancer au démarrage",
                symbol: "sunrise.fill",
                action: #selector(handleToggleLaunchAtLogin),
                checked: LaunchAtLogin.isEnabled
            )
            menu.addItem(loginItem)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quitter Luciole",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func buildBagModeSubmenu() -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false

        if case .bagMode(let session) = coordinator.mode {
            if session.expiresAt != nil {
                let extend = makeActionItem(
                    title: "Prolonger (+1 heure)",
                    symbol: "plus.circle",
                    action: #selector(handleExtendBagMode)
                )
                sub.addItem(extend)
            }
            let stop = makeActionItem(
                title: "Arrêter Bag Mode",
                symbol: "stop.circle",
                action: #selector(handleSelectACAwake)
            )
            sub.addItem(stop)
            sub.addItem(.separator())
            sub.addItem(.sectionHeader(title: "Changer la durée"))
        } else {
            sub.addItem(.sectionHeader(title: "Durée (Éco + garde-fous)"))
        }

        for duration in BagModeDuration.allCases {
            let item = NSMenuItem(
                title: duration.menuTitle,
                action: #selector(handleActivateBagMode(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = duration
            item.image = symbolImage(duration == .unlimited ? "infinity" : "timer")
            if case .bagMode(let session) = coordinator.mode, session.duration == duration {
                item.state = .on
            }
            sub.addItem(item)
        }

        return sub
    }

    private func buildGuardrailsSubmenu() -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false

        sub.addItem(.sectionHeader(title: "Batterie minimum"))
        for floor in LuciolePreferences.allowedBatteryFloors {
            let item = NSMenuItem(
                title: "Couper à \(floor) %",
                action: #selector(handleSelectBatteryFloor(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = floor
            item.state = (coordinator.preferences.bagBatteryFloorPercent == floor) ? .on : .off
            sub.addItem(item)
        }

        sub.addItem(.separator())
        sub.addItem(.sectionHeader(title: "Protections"))

        let autoExitItem = makeActionItem(
            title: "Quitter Bag Mode au rebranchement",
            symbol: "cable.connector",
            action: #selector(handleToggleAutoExitOnAC),
            checked: coordinator.preferences.bagAutoExitOnAC
        )
        sub.addItem(autoExitItem)

        let thermalInfo = NSMenuItem(
            title: "Protection chaleur : Active (30 s / 0 s)",
            action: nil,
            keyEquivalent: ""
        )
        thermalInfo.image = symbolImage("thermometer.medium")
        thermalInfo.isEnabled = false
        sub.addItem(thermalInfo)

        return sub
    }

    // MARK: - Actions

    @objc private func handleSelectACAwake() {
        coordinator.selectACAwake()
    }

    @objc private func handleSelectAlwaysSleep() {
        coordinator.selectAlwaysSleep()
    }

    @objc private func handleActivateBagMode(_ sender: NSMenuItem) {
        guard let duration = sender.representedObject as? BagModeDuration else { return }
        coordinator.activateBagMode(duration: duration)
    }

    @objc private func handleExtendBagMode() {
        coordinator.extendBagModeByOneHour()
    }

    @objc private func handleToggleLockOnLidClose() {
        coordinator.setLockOnLidClose(!coordinator.preferences.lockOnLidClose)
    }

    @objc private func handleSelectBatteryFloor(_ sender: NSMenuItem) {
        coordinator.setBagBatteryFloor(sender.tag)
    }

    @objc private func handleToggleAutoExitOnAC() {
        coordinator.setBagAutoExitOnAC(!coordinator.preferences.bagAutoExitOnAC)
    }

    @objc private func handleOpenBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleToggleLaunchAtLogin() {
        _ = LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
    }

    @objc private func handleInstallHelper() {
        let user = NSUserName()
        let bundledHelper = Bundle.main.resourceURL?
            .appendingPathComponent("luciole-power-helper").path ?? ""
        guard FileManager.default.fileExists(atPath: bundledHelper) else {
            let alert = NSAlert()
            alert.messageText = "Script d’installation introuvable"
            alert.informativeText = "Lance `Scripts/install.sh` depuis le dépôt Luciole pour autoriser le contrôle de veille."
            alert.runModal()
            return
        }

        let cmd = """
        mkdir -p /usr/local/libexec && \
        cp '\(bundledHelper)' /usr/local/libexec/luciole-power-helper && \
        chown root:wheel /usr/local/libexec/luciole-power-helper && \
        chmod 755 /usr/local/libexec/luciole-power-helper && \
        printf '%s ALL=(root) NOPASSWD: /usr/local/libexec/luciole-power-helper sleep disable, /usr/local/libexec/luciole-power-helper sleep enable, /usr/local/libexec/luciole-power-helper battery-mode 0, /usr/local/libexec/luciole-power-helper battery-mode 1, /usr/local/libexec/luciole-power-helper battery-mode 2\\n' '\(user)' > /etc/sudoers.d/luciole && \
        chmod 440 /etc/sudoers.d/luciole && \
        visudo -cf /etc/sudoers.d/luciole
        """

        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")
        var errorDict: NSDictionary?
        script?.executeAndReturnError(&errorDict)
        coordinator.recheckHelperAuthorization()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Helpers

    private func makeActionItem(
        title: String,
        symbol: String,
        action: Selector,
        checked: Bool = false
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = symbolImage(symbol)
        item.state = checked ? .on : .off
        return item
    }

    private func symbolImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        img?.isTemplate = true
        return img
    }

    private func makeTooltip() -> String {
        switch coordinator.mode {
        case .acAwake:
            return coordinator.snapshot.powerSource == .ac
                ? "Luciole · Éveillé sur secteur"
                : "Luciole · Veille normale sur batterie"
        case .bagMode:
            return "Luciole · Bag Mode actif"
        case .alwaysSleep:
            return "Luciole · Veille totale"
        }
    }
}
