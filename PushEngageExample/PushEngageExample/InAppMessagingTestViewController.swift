import UIKit
import PushEngage

/// In-App Messaging test screen. Campaigns are server-driven, so QA types
/// whatever event name a campaign is configured with (in the PushEngage
/// dashboard) rather than picking a fixed message type — mirrors Android's
/// InAppMessagingActivity.
class InAppMessagingTestViewController: UIViewController {

    private let eventNameField: UITextField = {
        let field = UITextField()
        field.placeholder = "Event name (as configured in the dashboard)"
        field.borderStyle = .roundedRect
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }()

    /// Optional trigger parameters as flat JSON, e.g. `{"cart_value": 150}`.
    /// A campaign's `trigger.conditions` are matched against these, so a campaign
    /// that declares conditions needs the matching values here. Mirrors Android's
    /// InAppMessagingActivity.
    private let parametersField: UITextField = {
        let field = UITextField()
        field.placeholder = #"Trigger parameters JSON, e.g. {"type": "banner"}"#
        field.borderStyle = .roundedRect
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        // JSON needs straight quotes; the iOS keyboard otherwise types curly ones.
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }()

    private let triggerButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("Trigger Event", for: .normal)
        button.titleLabel?.font = .boldSystemFont(ofSize: 16)
        button.backgroundColor = .systemBlue
        button.setTitleColor(.white, for: .normal)
        button.layer.cornerRadius = 8
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    /// Opens a tab bar layout that shows `setIAMInsetsProvider` keeping a
    /// bottom banner clear of the tab bar. Uses the event typed above, so point it
    /// at a campaign whose position is Bottom.
    private let bannerInsetsDemoButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("Banner Insets Demo (tab bar)", for: .normal)
        button.titleLabel?.font = .boldSystemFont(ofSize: 16)
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.systemBlue.cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "In-App Messaging"
        if #available(iOS 13.0, *) {
            view.backgroundColor = .systemBackground
        } else {
            view.backgroundColor = .white
        }
        setupUI()
        setupCustomActionHandler()
    }

    private func setupUI() {
        [eventNameField, parametersField, triggerButton, bannerInsetsDemoButton].forEach(view.addSubview)

        NSLayoutConstraint.activate([
            eventNameField.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            eventNameField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            eventNameField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            eventNameField.heightAnchor.constraint(equalToConstant: 44),

            parametersField.topAnchor.constraint(equalTo: eventNameField.bottomAnchor, constant: 12),
            parametersField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            parametersField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            parametersField.heightAnchor.constraint(equalToConstant: 44),

            triggerButton.topAnchor.constraint(equalTo: parametersField.bottomAnchor, constant: 16),
            triggerButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            triggerButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            triggerButton.heightAnchor.constraint(equalToConstant: 44),

            bannerInsetsDemoButton.topAnchor.constraint(equalTo: triggerButton.bottomAnchor, constant: 12),
            bannerInsetsDemoButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            bannerInsetsDemoButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            bannerInsetsDemoButton.heightAnchor.constraint(equalToConstant: 44)
        ])

        triggerButton.addTarget(self, action: #selector(triggerTapped), for: .touchUpInside)
        bannerInsetsDemoButton.addTarget(self, action: #selector(bannerInsetsDemoTapped), for: .touchUpInside)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    private func setupCustomActionHandler() {
        PushEngage.setIAMCustomActionHandler { actionId, parameters in
            print("Custom action received: \(actionId) with parameters: \(parameters)")
            DispatchQueue.main.async {
                var message = "Custom action: \(actionId)"
                if let action = parameters["action"] {
                    message += " — \(action)"
                }
                SdkEventLog.shared.append(message)
            }
        }
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    /// Parses the parameters field as a flat JSON object, keeping values as their
    /// JSON types (String/Number/Bool) so a campaign condition declaring
    /// `type: number` compares numerically. nil when the field is empty.
    private func parsedParameters() -> [String: Any]? {
        // Straighten curly quotes too, in case they were pasted in.
        let text = (parametersField.text ?? "")
            .replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
            .replacingOccurrences(of: "[\u{2018}\u{2019}]", with: "'", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            showToast("Parameters must be a flat JSON object")
            return nil
        }
        return object
    }

    /// Triggers an in-app message for the typed event name. A message displays
    /// only if a synced campaign is configured for that event and is eligible.
    @objc private func triggerTapped() {
        view.endEditing(true)
        let eventName = (eventNameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !eventName.isEmpty else {
            showToast("Enter an event name")
            return
        }

        let parameters = parsedParameters()
        print("Triggering in-app event: \(eventName), params: \(parameters ?? [:])")
        PushEngage.triggerIAMEvent(eventName: eventName,
                                   parameters: parameters) { [weak self] success, error in
            DispatchQueue.main.async {
                if success {
                    SdkEventLog.shared.append("Triggered IAM event '\(eventName)'")
                    self?.showToast("Triggered '\(eventName)'")
                } else {
                    let message = error?.localizedDescription ?? "unknown error"
                    SdkEventLog.shared.append("Failed to trigger '\(eventName)': \(message)")
                    self?.showToast("Failed to trigger '\(eventName)': \(message)")
                }
            }
        }
    }


    @objc private func bannerInsetsDemoTapped() {
        view.endEditing(true)
        let eventName = (eventNameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !eventName.isEmpty else {
            showToast("Enter the event of a Bottom-position campaign first")
            return
        }
        let demo = BannerInsetsDemoViewController(eventName: eventName, parameters: parsedParameters())
        demo.modalPresentationStyle = .fullScreen
        present(demo, animated: true)
    }

    private func showToast(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            alert.dismiss(animated: true)
        }
    }
}

// MARK: - Banner insets demo

/// A tab bar layout like many shopping apps, showing what
/// `PushEngage.setIAMInsetsProvider` can do for `top`/`bottom` banners:
/// - Off: no provider, the default layout (a bottom banner covers the tab bar).
/// - Fixed: the provider always returns the same space.
/// - Tab bar: the provider measures the visible tab bar on every screen and rotation.
/// - Per campaign: like Tab bar, but one campaign (the last one shown) sits flush.
/// The log shows each time the SDK asks the provider, and what it returned.
final class BannerInsetsDemoViewController: UITabBarController {

    enum InsetMode: Int, CaseIterable {
        case off, fixed, tabBar, perCampaign

        var title: String {
            switch self {
            case .off: return "Off"
            case .fixed: return "Fixed 120"
            case .tabBar: return "Tab bar"
            case .perCampaign: return "Per campaign"
            }
        }
    }

    private let eventName: String
    private let parameters: [String: Any]?
    private var insetMode: InsetMode
    /// The last campaign the provider was asked about; Per campaign keeps it flush.
    /// Remembered across launches so the case can be shown after a restart.
    private var lastMessageId: String? {
        get { UserDefaults.standard.string(forKey: "PEBannerInsetsDemoLastCampaign") }
        set { UserDefaults.standard.set(newValue, forKey: "PEBannerInsetsDemoLastCampaign") }
    }
    /// Receives one line per provider call, for the on-screen log.
    var onProviderCall: ((String) -> Void)?

    init(eventName: String, parameters: [String: Any]?, initialMode: InsetMode = .tabBar) {
        self.eventName = eventName
        self.parameters = parameters
        self.insetMode = initialMode
        super.init(nibName: nil, bundle: nil)
    }

    /// QA shortcut: launch with `-PEBannerInsetsDemoEvent <event>` (and optionally
    /// `-PEBannerInsetsDemoMode <0-3>`: Off, Fixed, Tab bar, Per campaign; Tab bar if
    /// omitted) to open the demo straight away. Needs a configured install (app ID set).
    static func presentFromLaunchArguments(over presenter: UIViewController?) {
        let defaults = UserDefaults.standard
        guard let presenter,
              let event = defaults.string(forKey: "PEBannerInsetsDemoEvent"), !event.isEmpty else { return }
        // `integer(forKey:)` returns 0 (Off) for a missing key, so read the optional value.
        // Launch arguments arrive as strings; `string(forKey:)` also converts numbers.
        let mode = defaults.string(forKey: "PEBannerInsetsDemoMode")
            .flatMap { Int($0) }
            .flatMap(InsetMode.init(rawValue:)) ?? .tabBar
        let demo = BannerInsetsDemoViewController(eventName: event, parameters: nil, initialMode: mode)
        demo.modalPresentationStyle = .fullScreen
        presenter.present(demo, animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let controls = BannerInsetsDemoControlsViewController(eventName: eventName, parameters: parameters, demo: self)
        let shop = UINavigationController(rootViewController: controls)
        shop.tabBarItem = UITabBarItem(title: "Shop", image: UIImage(systemName: "bag"), tag: 0)

        viewControllers = [shop] + [("Cart", "cart"), ("Account", "person"), ("Settings", "gearshape")]
            .enumerated().map { index, item in
                let placeholder = UIViewController()
                placeholder.view.backgroundColor = .systemBackground
                placeholder.tabBarItem = UITabBarItem(title: item.0, image: UIImage(systemName: item.1), tag: index + 1)
                return placeholder
            }
        setInsetMode(insetMode)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            PushEngage.setIAMInsetsProvider(nil)
        }
    }

    func setInsetMode(_ newMode: InsetMode) {
        insetMode = newMode
        guard newMode != .off else {
            PushEngage.setIAMInsetsProvider(nil)
            return
        }
        PushEngage.setIAMInsetsProvider { [weak self] message in
            guard let self else { return .zero }
            let insets = self.insets(for: message)
            let edge = message.position == .top ? insets.top : insets.bottom
            let position = message.position == .top ? "top" : "bottom"
            self.onProviderCall?("\(self.insetMode.title): \(position) \(message.messageId.suffix(6)) → \(Int(edge)) pt")
            if self.insetMode != .perCampaign { self.lastMessageId = message.messageId }
            return insets
        }
    }

    private func insets(for message: PEIAMMessageInfo) -> UIEdgeInsets {
        switch insetMode {
        case .off:
            return .zero
        case .fixed:
            // The same space everywhere, like a one-line fixed setting.
            return UIEdgeInsets(top: 120, left: 0, bottom: 120, right: 0)
        case .tabBar:
            return tabBarInsets()
        case .perCampaign:
            // One campaign sits flush at the bottom; every other one clears the tab bar.
            return message.messageId == lastMessageId ? .zero : tabBarInsets()
        }
    }

    /// The README's recipe, measuring this controller's own tab bar.
    private func tabBarInsets() -> UIEdgeInsets {
        guard let window = view.window else { return .zero }
        if tabBar.window != nil {
            // Tab bar at the bottom: keep bottom banners above it. The SDK already
            // keeps clear of the safe area itself.
            guard !tabBar.isHidden else { return .zero }
            let bar = tabBar.convert(tabBar.bounds, to: window)
            let bottom = window.bounds.height - window.safeAreaInsets.bottom - bar.minY
            return UIEdgeInsets(top: 0, left: 0, bottom: max(0, bottom), right: 0)
        }
        // iPad on iOS 18 and later shows the tab bar at the top, in a view of its own.
        // The screen's safe area already makes room for it, so keep top banners below that.
        guard #available(iOS 18.0, *), traitCollection.userInterfaceIdiom == .pad,
              !isTabBarHidden else { return .zero }
        var screen = selectedViewController
        while let nav = screen as? UINavigationController { screen = nav.topViewController }
        guard let screen else { return .zero }
        let top = screen.view.safeAreaInsets.top - window.safeAreaInsets.top
        return UIEdgeInsets(top: max(0, top), left: 0, bottom: 0, right: 0)
    }

    var currentInsetMode: InsetMode { insetMode }
}

/// The demo's first tab: the mode picker, the provider log and the buttons that show a banner.
private final class BannerInsetsDemoControlsViewController: UIViewController {

    private let eventName: String
    private let parameters: [String: Any]?
    private let showsTabBar: Bool
    private weak var demo: BannerInsetsDemoViewController?
    private let logLabel = UILabel()
    private var logLines: [String] = []

    init(eventName: String, parameters: [String: Any]?, demo: BannerInsetsDemoViewController?, showsTabBar: Bool = true) {
        self.eventName = eventName
        self.parameters = parameters
        self.demo = demo
        self.showsTabBar = showsTabBar
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = !showsTabBar
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // navigationItem.title, not title: setting `title` would also rename the "Shop" tab.
        navigationItem.title = showsTabBar ? "Banner Insets Demo" : "Screen Without Tab Bar"
        view.backgroundColor = .systemBackground
        if showsTabBar {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true)
            })
        }

        let info = UILabel()
        info.numberOfLines = 0
        info.font = .preferredFont(forTextStyle: .footnote)
        info.textColor = .secondaryLabel
        info.text = "Event: \(eventName)\nShows that campaign. Use one whose position is Bottom."

        logLabel.numberOfLines = 0
        logLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        logLabel.textColor = .secondaryLabel
        logLabel.text = "Provider calls appear here."

        var rows: [UIView] = [info]

        if showsTabBar {
            let picker = UISegmentedControl(items: BannerInsetsDemoViewController.InsetMode.allCases.map(\.title))
            picker.selectedSegmentIndex = demo?.currentInsetMode.rawValue ?? 0
            picker.addAction(UIAction { [weak self, weak picker] _ in
                guard let index = picker?.selectedSegmentIndex,
                      let mode = BannerInsetsDemoViewController.InsetMode(rawValue: index) else { return }
                self?.demo?.setInsetMode(mode)
            }, for: .valueChanged)
            rows.append(picker)
            demo?.onProviderCall = { [weak self] line in self?.appendLog(line) }
        }

        rows.append(makeButton("Show banner") { [weak self] in self?.showBanner() })

        if showsTabBar {
            rows.append(makeButton("Open screen without tab bar") { [weak self] in
                guard let self else { return }
                let detail = BannerInsetsDemoControlsViewController(eventName: self.eventName,
                                                                    parameters: self.parameters,
                                                                    demo: nil,
                                                                    showsTabBar: false)
                self.navigationController?.pushViewController(detail, animated: true)
            })
            rows.append(logLabel)
        }

        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20)
        ])
    }

    private func appendLog(_ line: String) {
        logLines.append(line)
        logLabel.text = "Provider calls:\n" + logLines.suffix(4).joined(separator: "\n")
    }

    private func makeButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .boldSystemFont(ofSize: 16)
        button.contentHorizontalAlignment = .leading
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func showBanner() {
        PushEngage.triggerIAMEvent(eventName: eventName, parameters: parameters) { success, error in
            DispatchQueue.main.async {
                let result = success ? "Triggered '\(self.eventName)'"
                                     : "Failed to trigger '\(self.eventName)': \(error?.localizedDescription ?? "unknown error")"
                SdkEventLog.shared.append(result)
            }
        }
    }
}
