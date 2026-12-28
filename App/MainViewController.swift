import UIKit
import UniformTypeIdentifiers

final class MainViewController: UIViewController {

    private let settings = SettingsStore()
    private let translator = TranslatorService()
    private var testTask: Task<Void, Never>?
    private var testRequestID: UInt64 = 0

    private let apiKeyField: UITextField = {
        let tf = UITextField()
        tf.placeholder = "Dán Gemini API Key (AIza...)"
        tf.borderStyle = .roundedRect
        tf.isSecureTextEntry = true
        tf.autocapitalizationType = .none
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.smartQuotesType = .no
        tf.smartDashesType = .no
        tf.clearButtonMode = .whileEditing
        tf.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        return tf
    }()

    private let toggleEyeButton: UIButton = {
        let btn = UIButton(type: .system)
        btn.setTitle("Hiện", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        return btn
    }()

    private let modelField: UITextField = {
        let tf = UITextField()
        tf.placeholder = SettingsStore.defaultModelName
        tf.borderStyle = .roundedRect
        tf.autocapitalizationType = .none
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.smartQuotesType = .no
        tf.smartDashesType = .no
        tf.clearButtonMode = .whileEditing
        tf.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        return tf
    }()

    private lazy var presetControl: UISegmentedControl = {
        let sc = UISegmentedControl(items: [
            "Nhanh (3.5-lite)",
            "Chất lượng (3.8-flash)"
        ])
        sc.addTarget(self, action: #selector(presetChanged), for: .valueChanged)
        return sc
    }()

    private let syncStatusLabel: UILabel = {
        let lbl = UILabel()
        lbl.numberOfLines = 0
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        return lbl
    }()

    private let resultLabel: UILabel = {
        let lbl = UILabel()
        lbl.numberOfLines = 0
        lbl.font = .systemFont(ofSize: 14)
        lbl.textColor = .secondaryLabel
        lbl.text = "Bấm \"Test API\" để kiểm tra tốc độ và chất lượng dịch."
        return lbl
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "ChatTrans"
        view.backgroundColor = .systemBackground
        setupLayout()
        loadSavedSettings()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(remaskAPIKeyOnBackground),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    deinit {
        testTask?.cancel()
    }

    private func setupLayout() {
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        toggleEyeButton.addTarget(self, action: #selector(toggleKeyVisibility), for: .touchUpInside)

        let keyHeaderRow = UIStackView(arrangedSubviews: [makeSectionLabel("1. Gemini API Key"), toggleEyeButton])
        keyHeaderRow.axis = .horizontal
        keyHeaderRow.distribution = .equalSpacing

        modelField.addTarget(self, action: #selector(modelFieldEdited), for: .editingChanged)

        let saveButton = makeActionButton(
            title: "Save",
            background: .systemBlue,
            action: #selector(saveTapped)
        )
        let testButton = makeActionButton(
            title: "Test API",
            background: .systemIndigo,
            action: #selector(testAPITapped)
        )
        let primaryButtons = UIStackView(arrangedSubviews: [saveButton, testButton])
        primaryButtons.axis = .horizontal
        primaryButtons.spacing = 10
        primaryButtons.distribution = .fillEqually

        let copyToKeyboardButton = makeActionButton(
            title: "Copy cấu hình sang Bàn phím (Free Apple ID)",
            background: .secondarySystemFill,
            foreground: .label,
            action: #selector(copyConfigForKeyboardTapped)
        )

        let resultBox = UIView()
        resultBox.backgroundColor = .secondarySystemBackground
        resultBox.layer.cornerRadius = 10
        resultLabel.translatesAutoresizingMaskIntoConstraints = false
        resultBox.addSubview(resultLabel)
        NSLayoutConstraint.activate([
            resultLabel.topAnchor.constraint(equalTo: resultBox.topAnchor, constant: 10),
            resultLabel.leadingAnchor.constraint(equalTo: resultBox.leadingAnchor, constant: 12),
            resultLabel.trailingAnchor.constraint(equalTo: resultBox.trailingAnchor, constant: -12),
            resultLabel.bottomAnchor.constraint(equalTo: resultBox.bottomAnchor, constant: -10)
        ])

        let guideLabel = UILabel()
        guideLabel.numberOfLines = 0
        guideLabel.font = .systemFont(ofSize: 13.5)
        guideLabel.textColor = .label
        guideLabel.text = """
        3 bước bật bàn phím trên iPhone:
        1. Mở Cài đặt → Cài đặt chung → Bàn phím → Các bàn phím → Thêm bàn phím mới → chọn ChatTrans.
        2. Chạm vào ChatTrans → bật "Cho phép truy cập đầy đủ" (Allow Full Access) để bàn phím gọi được Gemini API.
        3. Khi chat: gõ tiếng Việt bằng bàn phím mặc định → bấm 🌐 sang ChatTrans → chạm Tự nhiên / Thân mật / Lịch sự (nếu cài qua Free Apple ID, bấm "Copy cấu hình" ở trên rồi chạm 🔑 trên bàn phím 1 lần).
        """

        [
            keyHeaderRow,
            apiKeyField,
            makeSectionLabel("2. Model Gemini (chọn nhanh hoặc tự nhập tên model)"),
            presetControl,
            modelField,
            syncStatusLabel,
            primaryButtons,
            copyToKeyboardButton,
            resultBox,
            makeSectionLabel("Hướng dẫn kích hoạt"),
            guideLabel
        ].forEach { stack.addArrangedSubview($0) }

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24)
        ])
    }

    private func loadSavedSettings() {
        apiKeyField.text = settings.apiKey
        modelField.text = settings.modelName
        syncPresetSelection(with: settings.modelName)

        if settings.isAppGroupAvailable {
            syncStatusLabel.textColor = .systemGreen
            syncStatusLabel.text = "✓ App Group (group.com.chattrans.shared) hoạt động: Bàn phím tự động đồng bộ."
        } else {
            syncStatusLabel.textColor = .systemOrange
            syncStatusLabel.text = "⚠ Free Apple ID (App Group bị giới hạn): Sau khi Save, bấm \"Copy cấu hình sang Bàn phím\" rồi chạm 🔑 trên bàn phím 1 lần."
        }
    }

    private func syncPresetSelection(with model: String) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == SettingsStore.defaultModelName {
            presetControl.selectedSegmentIndex = 0
        } else if trimmed == SettingsStore.highQualityModelName {
            presetControl.selectedSegmentIndex = 1
        } else {
            presetControl.selectedSegmentIndex = UISegmentedControl.noSegment
        }
    }

    @objc private func presetChanged() {
        if presetControl.selectedSegmentIndex == 0 {
            modelField.text = SettingsStore.defaultModelName
        } else if presetControl.selectedSegmentIndex == 1 {
            modelField.text = SettingsStore.highQualityModelName
        }
    }

    @objc private func modelFieldEdited() {
        syncPresetSelection(with: modelField.text ?? "")
    }

    @objc private func toggleKeyVisibility() {
        apiKeyField.isSecureTextEntry.toggle()
        toggleEyeButton.setTitle(apiKeyField.isSecureTextEntry ? "Hiện" : "Ẩn", for: .normal)
    }

    @objc private func remaskAPIKeyOnBackground() {
        if !apiKeyField.isSecureTextEntry {
            apiKeyField.isSecureTextEntry = true
            toggleEyeButton.setTitle("Hiện", for: .normal)
        }
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @discardableResult
    private func persistInputs() -> Bool {
        let enteredKey = (apiKeyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !enteredKey.isEmpty, !SettingsStore.isValidCredentialToken(enteredKey) {
            resultLabel.textColor = .systemRed
            resultLabel.text = "API Key không hợp lệ (chỉ chứa ký tự ASCII không khoảng trắng, tối thiểu 16 ký tự)."
            return false
        }

        let enteredModel = (modelField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let targetModel = enteredModel.isEmpty ? SettingsStore.defaultModelName : enteredModel
        guard SettingsStore.isValidModelIdentifier(targetModel) else {
            resultLabel.textColor = .systemRed
            resultLabel.text = "Tên model không hợp lệ (bắt đầu bằng chữ/số, chỉ chứa chữ, số, '.', '-', '_')."
            return false
        }

        settings.apiKey = enteredKey
        settings.modelName = targetModel
        apiKeyField.text = settings.apiKey
        modelField.text = settings.modelName
        syncPresetSelection(with: settings.modelName)
        return true
    }

    @objc private func saveTapped() {
        dismissKeyboard()
        cancelActiveTest()
        guard persistInputs() else { return }
        resultLabel.textColor = .systemGreen
        if settings.apiKey.isEmpty {
            resultLabel.text = settings.isAppGroupAvailable
                ? "Đã xoá API Key trên cả App và Bàn phím. Model: \(settings.modelName)"
                : "Đã xoá API Key trong App. Bấm \"Copy cấu hình sang Bàn phím\" rồi chạm 🔑 để xoá nốt trên Bàn phím."
        } else {
            resultLabel.text = "Đã lưu cấu hình! Model: \(settings.modelName)"
        }
    }

    @objc private func copyConfigForKeyboardTapped() {
        dismissKeyboard()
        cancelActiveTest()
        guard persistInputs() else { return }
        let isClearing = settings.apiKey.isEmpty
        guard let payload = isClearing ? settings.exportClearKeyClipboardPayload() : settings.exportClipboardPayload() else {
            resultLabel.textColor = .systemRed
            resultLabel.text = "Không thể tạo gói cấu hình cho bàn phím."
            return
        }
        // Local-only, auto-expiring (120s) pasteboard item prevents Universal Clipboard broadcast
        // and auto-clears even if the user forgets to import inside the keyboard.
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: payload]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(120)
            ]
        )
        resultLabel.textColor = .systemBlue
        resultLabel.text = isClearing
            ? "Đã copy lệnh xoá API Key (tự huỷ sau 2 phút). Mở bàn phím ChatTrans → bấm 🔑 để xoá key trên bàn phím."
            : "Đã copy cấu hình (tự huỷ sau 2 phút). Mở ứng dụng chat → chuyển sang bàn phím ChatTrans → bấm 🔑."
    }

    private func cancelActiveTest() {
        testRequestID &+= 1
        testTask?.cancel()
        testTask = nil
    }

    @objc private func testAPITapped() {
        dismissKeyboard()
        cancelActiveTest()
        guard persistInputs() else { return }
        let key = settings.apiKey
        let model = settings.modelName
        guard !key.isEmpty else {
            resultLabel.textColor = .systemRed
            resultLabel.text = "Chưa có API Key để kiểm tra."
            return
        }

        let requestID = testRequestID
        let sample = "Tối nay mình ghé trễ tầm 15 phút nha, mọi người cứ gọi món trước đi đừng đợi mình!"
        resultLabel.textColor = .secondaryLabel
        resultLabel.text = "Đang gửi thử nghiệm tới \(model)..."

        testTask = Task { [weak self] in
            guard let self else { return }
            let start = ContinuousClock.now
            do {
                let translated = try await self.translator.translate(
                    text: sample,
                    tone: .natural,
                    contextFromOtherPerson: "Hey, everyone's at the restaurant now. Where are you?",
                    apiKey: key,
                    modelName: model
                )
                guard !Task.isCancelled, self.testRequestID == requestID else { return }
                let elapsed = start.duration(to: ContinuousClock.now)
                let ms = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
                self.resultLabel.textColor = .label
                self.resultLabel.text = """
                ✓ Thành công (\(ms) ms • \(model))
                Mẫu: "\(sample)"
                Dịch: \(translated)
                """
            } catch is CancellationError {
                return
            } catch let err as TranslatorError {
                guard !Task.isCancelled, self.testRequestID == requestID, err != .cancelled else { return }
                self.resultLabel.textColor = .systemRed
                self.resultLabel.text = "✗ Lỗi: \(err.userMessage)"
            } catch {
                guard !Task.isCancelled, self.testRequestID == requestID else { return }
                self.resultLabel.textColor = .systemRed
                self.resultLabel.text = "✗ Lỗi kết nối mạng."
            }
        }
    }

    // MARK: - UI Helpers

    private func makeSectionLabel(_ text: String) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = .systemFont(ofSize: 14, weight: .semibold)
        return lbl
    }

    private func makeActionButton(
        title: String,
        background: UIColor,
        foreground: UIColor = .white,
        action: Selector
    ) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(foreground, for: .normal)
        btn.backgroundColor = background
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.layer.cornerRadius = 10
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }
}
