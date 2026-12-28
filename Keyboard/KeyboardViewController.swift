import UIKit

/// Adapter bridging `UITextDocumentProxy` to `TextDocumentProxying` without invalid protocol-inheritance syntax.
private final class LiveTextDocumentProxyAdapter: TextDocumentProxying {
    private let proxy: UITextDocumentProxy

    init(proxy: UITextDocumentProxy) {
        self.proxy = proxy
    }

    var documentContextBeforeInput: String? { proxy.documentContextBeforeInput }
    var documentContextAfterInput: String? { proxy.documentContextAfterInput }
    var selectedText: String? { proxy.selectedText }
    var hasText: Bool { proxy.hasText }

    func insertText(_ text: String) {
        proxy.insertText(text)
    }

    func deleteBackward() {
        proxy.deleteBackward()
    }
}

/// Compact (~180pt) UIKit utility keyboard extension for 1-tap Vietnamese-to-English chat translation.
/// Built with pure UIKit + URLSession to stay well below the ~50MB iOS Keyboard Extension RAM ceiling.
final class KeyboardViewController: UIInputViewController {

    private let settings = SettingsStore()
    private let translator = TranslatorService()
    private let textSession = KeyboardTextSession()

    private var activeTask: Task<Void, Never>?
    private var activeRequestID: UInt64 = 0
    private var backspaceTask: Task<Void, Never>?
    private var isClipboardContextEnabled = false

    private let statusLabel: UILabel = {
        let lbl = UILabel()
        lbl.text = "Ready"
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .secondaryLabel
        lbl.lineBreakMode = .byTruncatingTail
        lbl.adjustsFontSizeToFitWidth = true
        lbl.minimumScaleFactor = 0.8
        lbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return lbl
    }()

    private lazy var modelButton: UIButton = {
        let btn = makePillButton(title: shortModelLabel(settings.modelName), fontSize: 11)
        btn.accessibilityLabel = "Đổi model Gemini"
        btn.addTarget(self, action: #selector(cycleModelTapped), for: .touchUpInside)
        return btn
    }()

    private lazy var importKeyButton: UIButton = {
        let btn = makePillButton(title: "🔑", fontSize: 12)
        btn.accessibilityLabel = "Lưu API Key từ Clipboard"
        btn.addTarget(self, action: #selector(importKeyFromClipboardTapped), for: .touchUpInside)
        return btn
    }()

    private lazy var contextToggleButton: UIButton = {
        let btn = makePillButton(title: "Ngữ cảnh", fontSize: 11)
        btn.accessibilityLabel = "Ngữ cảnh từ Clipboard"
        btn.addTarget(self, action: #selector(toggleClipboardContextTapped), for: .touchUpInside)
        return btn
    }()

    private lazy var naturalButton = makeToneButton(title: "Tự nhiên", subtitle: "Natural", tag: 0)
    private lazy var casualButton = makeToneButton(title: "Thân mật", subtitle: "Casual", tag: 1)
    private lazy var politeButton = makeToneButton(title: "Lịch sự", subtitle: "Polite", tag: 2)

    private lazy var globeButton: UIButton = {
        let btn = makeControlButton(title: "🌐")
        btn.accessibilityLabel = "Đổi bàn phím"
        btn.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return btn
    }()

    private lazy var undoButton: UIButton = {
        let btn = makeControlButton(title: "Hoàn tác")
        btn.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        return btn
    }()

    private lazy var pasteTranslateButton: UIButton = {
        let btn = makeControlButton(title: "Dán & Dịch")
        btn.addTarget(self, action: #selector(pasteAndTranslateTapped), for: .touchUpInside)
        return btn
    }()

    private lazy var backspaceButton: UIButton = {
        let btn = makeControlButton(title: "⌫")
        btn.accessibilityLabel = "Xoá lùi"
        btn.addTarget(self, action: #selector(backspaceTouchDown), for: .touchDown)
        btn.addTarget(
            self,
            action: #selector(backspaceTouchUp),
            for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit]
        )
        return btn
    }()

    deinit {
        activeTask?.cancel()
        backspaceTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupLayout()
        refreshUIState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateButtonTitle(modelButton, title: shortModelLabel(settings.modelName))
        refreshUIState()
        if !hasFullAccess {
            setStatus("Bật 'Cho phép truy cập đầy đủ' trong Cài đặt", isError: true)
        } else if settings.apiKey.isEmpty {
            setStatus("Thiếu API Key — mở App hoặc copy key bấm 🔑", isError: true)
        } else if activeTask == nil {
            setStatus("Ready", isError: false)
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Show 🌐 when iOS requires an in-keyboard input switcher; on Face ID iPhones where iOS
        // renders the system Globe bar underneath, hide the duplicate while system switching stays clean.
        globeButton.isHidden = !needsInputModeSwitchKey
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelActiveTranslation()
        stopBackspaceRepeat()
        textSession.clearHistory()
        isClipboardContextEnabled = false
        refreshUIState()
    }

    // MARK: - Layout (~180pt Compact Height, Zero Auto Layout Conflicts)

    private func setupLayout() {
        view.backgroundColor = .secondarySystemBackground

        let nonRequired = UILayoutPriority(999)
        let heightConstraint = view.heightAnchor.constraint(equalToConstant: 180)
        heightConstraint.priority = nonRequired
        heightConstraint.isActive = true

        let topBar = UIStackView(arrangedSubviews: [statusLabel, modelButton, importKeyButton, contextToggleButton])
        topBar.axis = .horizontal
        topBar.spacing = 6
        topBar.alignment = .center

        let toneRow = UIStackView(arrangedSubviews: [naturalButton, casualButton, politeButton])
        toneRow.axis = .horizontal
        toneRow.spacing = 8
        toneRow.distribution = .fillEqually

        let bottomRow = UIStackView(arrangedSubviews: [globeButton, undoButton, pasteTranslateButton, backspaceButton])
        bottomRow.axis = .horizontal
        bottomRow.spacing = 8
        bottomRow.distribution = .fillProportionally

        let rootStack = UIStackView(arrangedSubviews: [topBar, toneRow, bottomRow])
        rootStack.axis = .vertical
        rootStack.spacing = 8
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)

        // Priority 999 prevents conflicts against UIStackView's UISV-hiding (globeButton.width == 0 on Face ID)
        // and UIKit's transient 0x0 UIView-Encapsulated-Layout host pass before presentation.
        let topBarHeight = topBar.heightAnchor.constraint(equalToConstant: 28)
        topBarHeight.priority = nonRequired
        let bottomRowHeight = bottomRow.heightAnchor.constraint(equalToConstant: 40)
        bottomRowHeight.priority = nonRequired
        let globeWidth = globeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44)
        globeWidth.priority = nonRequired
        let backspaceWidth = backspaceButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 48)
        backspaceWidth.priority = nonRequired
        let rootTrailing = rootStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8)
        rootTrailing.priority = nonRequired
        let rootBottom = rootStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8)
        rootBottom.priority = nonRequired

        NSLayoutConstraint.activate([
            topBarHeight,
            bottomRowHeight,
            globeWidth,
            backspaceWidth,
            rootStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            rootStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            rootTrailing,
            rootBottom
        ])
    }

    // MARK: - Actions

    private func cancelActiveTranslation() {
        activeRequestID &+= 1
        activeTask?.cancel()
        activeTask = nil
    }

    @objc private func toggleClipboardContextTapped() {
        guard ensureFullAccess() else { return }
        isClipboardContextEnabled.toggle()
        refreshContextButtonAppearance()
        setStatus(
            isClipboardContextEnabled ? "Ngữ cảnh Clipboard: BẬT" : "Ngữ cảnh Clipboard: TẮT",
            isError: false
        )
    }

    @objc private func cycleModelTapped() {
        let nextModel = (settings.modelName == SettingsStore.defaultModelName)
            ? SettingsStore.highQualityModelName
            : SettingsStore.defaultModelName
        settings.modelName = nextModel
        updateButtonTitle(modelButton, title: shortModelLabel(nextModel))
        setStatus("Model: \(nextModel)", isError: false)
    }

    @objc private func importKeyFromClipboardTapped() {
        guard ensureFullAccess() else { return }
        let result = settings.importFromClipboardString(UIPasteboard.general.string)
        switch result {
        case .importedConfig(let model):
            // Immediately scrub credentials from the shared system pasteboard after import.
            UIPasteboard.general.items = []
            updateButtonTitle(modelButton, title: shortModelLabel(model))
            setStatus("Đã lưu Key & Model (\(shortModelLabel(model)))!", isError: false)
        case .importedRawKey:
            UIPasteboard.general.items = []
            setStatus("Đã lưu Gemini API Key!", isError: false)
        case .clearedKey:
            UIPasteboard.general.items = []
            setStatus("Đã xoá API Key trên bàn phím!", isError: false)
        case .invalidOrEmpty:
            setStatus("Clipboard không chứa API Key (AIza...)", isError: true)
        }
    }

    @objc private func toneButtonTapped(_ sender: UIButton) {
        let tone: TranslationTone
        switch sender.tag {
        case 1: tone = .casual
        case 2: tone = .polite
        default: tone = .natural
        }
        startDraftTranslation(tone: tone)
    }

    @objc private func pasteAndTranslateTapped() {
        cancelActiveTranslation()
        guard ensureFullAccess(), ensureNotSecureField() else { return }
        let key = settings.apiKey
        guard !key.isEmpty else {
            setStatus(TranslatorError.missingAPIKey.userMessage, isError: true)
            return
        }

        let proxyAdapter = LiveTextDocumentProxyAdapter(proxy: textDocumentProxy)
        // Clipboard is read via @autoclosure ONLY after confirming the text field is empty.
        let prep = textSession.preparePasteTranslation(
            proxy: proxyAdapter,
            clipboard: UIPasteboard.general.string
        )

        switch prep {
        case .inputNotEmpty:
            setStatus("Ô nhập chưa trống", isError: true)
        case .emptyClipboard:
            setStatus("Clipboard trống", isError: true)
        case .credentialInClipboard:
            setStatus("Clipboard chứa API Key — bấm 🔑 để lưu", isError: true)
        case .clipboardTooLong:
            setStatus(TranslatorError.inputTooLong.userMessage, isError: true)
        case .ready(let clipboardText, let snapshot):
            executeTranslationRequest(
                sourceText: clipboardText,
                tone: .natural,
                contextFromOtherPerson: nil,
                isPasteMode: true,
                snapshot: snapshot,
                apiKey: key,
                modelName: settings.modelName
            )
        }
    }

    @objc private func undoTapped() {
        cancelActiveTranslation()
        guard ensureNotSecureField() else { return }
        let proxyAdapter = LiveTextDocumentProxyAdapter(proxy: textDocumentProxy)
        switch textSession.performUndo(proxy: proxyAdapter) {
        case .restored:
            setStatus("Đã hoàn tác", isError: false)
        case .nothingToUndo:
            setStatus("Chưa có nội dung để hoàn tác", isError: true)
        case .contextMismatch:
            setStatus("Không thể hoàn tác (con trỏ đã đổi)", isError: true)
        }
        refreshUIState()
    }

    @objc private func backspaceTouchDown() {
        cancelActiveTranslation()
        textDocumentProxy.deleteBackward()
        stopBackspaceRepeat()
        backspaceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled, let self else { break }
                self.textDocumentProxy.deleteBackward()
            }
        }
    }

    @objc private func backspaceTouchUp() {
        stopBackspaceRepeat()
    }

    private func stopBackspaceRepeat() {
        backspaceTask?.cancel()
        backspaceTask = nil
    }

    // MARK: - Translation Execution

    private func startDraftTranslation(tone: TranslationTone) {
        cancelActiveTranslation()
        guard ensureFullAccess(), ensureNotSecureField() else { return }
        let key = settings.apiKey
        guard !key.isEmpty else {
            setStatus(TranslatorError.missingAPIKey.userMessage, isError: true)
            return
        }

        let proxyAdapter = LiveTextDocumentProxyAdapter(proxy: textDocumentProxy)
        let contextEnabled = isClipboardContextEnabled

        // Known iOS limitation: `textDocumentProxy.documentContextBeforeInput` only reads up to
        // the current paragraph / internal text buffer preceding the cursor.
        // Clipboard is accessed lazily via @autoclosure only when `contextEnabled` is true and draft is non-empty.
        let prep = textSession.prepareDraftTranslation(
            proxy: proxyAdapter,
            clipboard: UIPasteboard.general.string,
            useClipboardContext: contextEnabled
        )

        switch prep {
        case .emptyDraft:
            setStatus("Chưa có chữ để dịch", isError: true)
        case .draftTooLong:
            setStatus(TranslatorError.inputTooLong.userMessage, isError: true)
        case .ready(let draft, let context, let snapshot):
            executeTranslationRequest(
                sourceText: draft,
                tone: tone,
                contextFromOtherPerson: context,
                isPasteMode: false,
                snapshot: snapshot,
                apiKey: key,
                modelName: settings.modelName
            )
        }
    }

    private func executeTranslationRequest(
        sourceText: String,
        tone: TranslationTone,
        contextFromOtherPerson: String?,
        isPasteMode: Bool,
        snapshot: KeyboardTextSnapshot,
        apiKey: String,
        modelName: String
    ) {
        cancelActiveTranslation()
        let requestID = activeRequestID
        setStatus("Translating...", isError: false)

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let translated = try await self.translator.translate(
                    text: sourceText,
                    tone: tone,
                    contextFromOtherPerson: contextFromOtherPerson,
                    apiKey: apiKey,
                    modelName: modelName
                )
                guard !Task.isCancelled, self.activeRequestID == requestID else { return }

                let liveProxy = LiveTextDocumentProxyAdapter(proxy: self.textDocumentProxy)
                let outcome = self.textSession.applyTranslation(
                    translated,
                    originalDraft: sourceText,
                    isPasteMode: isPasteMode,
                    snapshot: snapshot,
                    proxy: liveProxy
                )
                switch outcome {
                case .applied:
                    self.setStatus("Ready", isError: false)
                case .abortedContextChanged:
                    self.setStatus("Văn bản/con trỏ đã đổi, huỷ chèn", isError: true)
                }
                self.refreshUIState()
            } catch is CancellationError {
                return
            } catch let err as TranslatorError {
                guard !Task.isCancelled, self.activeRequestID == requestID, err != .cancelled else { return }
                self.setStatus(err.userMessage, isError: true)
                self.refreshUIState()
            } catch {
                guard !Task.isCancelled, self.activeRequestID == requestID else { return }
                self.setStatus(TranslatorError.offline.userMessage, isError: true)
                self.refreshUIState()
            }
        }
    }

    // MARK: - Helpers

    private func ensureFullAccess() -> Bool {
        guard hasFullAccess else {
            setStatus("Bật 'Cho phép truy cập đầy đủ' trong Cài đặt", isError: true)
            return false
        }
        return true
    }

    private func ensureNotSecureField() -> Bool {
        guard textDocumentProxy.isSecureTextEntry != true else {
            setStatus("Không dịch trong ô mật khẩu", isError: true)
            return false
        }
        return true
    }

    private func setStatus(_ message: String, isError: Bool) {
        statusLabel.text = message
        statusLabel.textColor = isError ? .systemRed : .secondaryLabel
    }

    private func refreshUIState() {
        refreshContextButtonAppearance()
        undoButton.alpha = textSession.canUndo ? 1.0 : 0.55
    }

    private func refreshContextButtonAppearance() {
        guard var config = contextToggleButton.configuration else { return }
        if isClipboardContextEnabled {
            config.baseBackgroundColor = .systemBlue
            config.baseForegroundColor = .white
        } else {
            config.baseBackgroundColor = .tertiarySystemFill
            config.baseForegroundColor = .label
        }
        contextToggleButton.configuration = config
    }

    private func updateButtonTitle(_ button: UIButton, title: String) {
        if var config = button.configuration {
            config.title = title
            button.configuration = config
        } else {
            button.setTitle(title, for: .normal)
        }
    }

    private func shortModelLabel(_ model: String) -> String {
        if model == SettingsStore.defaultModelName { return "⚡3.5-lite" }
        if model == SettingsStore.highQualityModelName { return "✨3.8" }
        return String(model.replacingOccurrences(of: "gemini-", with: "").prefix(8))
    }

    private func makePillButton(title: String, fontSize: CGFloat) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.titleLineBreakMode = .byTruncatingTail
        config.cornerStyle = .medium
        config.baseBackgroundColor = .tertiarySystemFill
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
            return outgoing
        }

        let btn = UIButton(configuration: config)
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        return btn
    }

    private func makeToneButton(title: String, subtitle: String, tag: Int) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.subtitle = subtitle
        config.titleAlignment = .center
        config.titleLineBreakMode = .byTruncatingTail
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
        config.baseBackgroundColor = .systemBackground
        config.baseForegroundColor = .label
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            return outgoing
        }
        config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 11, weight: .regular)
            outgoing.foregroundColor = UIColor.secondaryLabel
            return outgoing
        }

        let btn = UIButton(configuration: config)
        btn.tag = tag
        btn.addTarget(self, action: #selector(toneButtonTapped(_:)), for: .touchUpInside)
        return btn
    }

    private func makeControlButton(title: String) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.label, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.titleLabel?.minimumScaleFactor = 0.85
        btn.backgroundColor = .tertiarySystemFill
        btn.layer.cornerRadius = 8
        return btn
    }
}
