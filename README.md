# ChatTrans — iOS Context-Aware Vietnamese → English Chat Keyboard

**ChatTrans** là bàn phím tiện ích iOS siêu gọn (~180pt, gói `.ipa` chỉ **~191 KB**, 100% Swift thuần + UIKit + `URLSession` + `Security` Keychain, **0 thư viện bên thứ ba**, RAM thực tế << 50MB) giúp dịch câu chat tiếng Việt sang tiếng Anh nhắn tin tự nhiên như người bản xứ chỉ với **1 chạm**.

> **Triết lý thiết kế:** Không làm lại bàn phím gõ chữ QWERTY/Telex. Bạn gõ tiếng Việt siêu mượt trên bàn phím gốc của iOS → bấm nút **🌐 (Globe)** sang **ChatTrans** → chạm **Tự nhiên / Thân mật / Lịch sự** để thay thế ngay tại chỗ.

---

## 1. Lấy Gemini API Key miễn phí

1. Truy cập [Google AI Studio — API Keys](https://aistudio.google.com/apikey) và đăng nhập tài khoản Google.
2. Nhấn **Create API key** → sao chép chuỗi key có dạng `AIza...`.
3. **Model hỗ trợ:**
   - Mặc định: **`gemini-3.5-flash-lite`** (tốc độ phản hồi cực nhanh, tối ưu chi phí/hạn mức miễn phí).
   - Chế độ chất lượng cao: **`gemini-3.8-flash`** (chọn nhanh 1 chạm trong App hoặc nút `⚡3.5-lite` ↔ `✨3.8` ngay trên bàn phím).
   - Tuỳ chỉnh tự do: Nhập bất kỳ tên model Gemini nào trong màn hình cài đặt mà không cần sửa code.
4. **Bảo mật & Quyền riêng tư:**
   - Gửi key duy nhất qua HTTP header `x-goog-api-key` (không bao giờ gắn trên URL query), dùng `URLSessionConfiguration.ephemeral` (tắt cache đĩa, tắt cookie, chặn HTTP redirect).
   - Tuyệt đối **không ghi log** nội dung tin nhắn, clipboard hay API Key.
   - Chống gửi nhầm API Key vào khung chat nếu trong Clipboard đang chứa chuỗi `AIza...` hoặc gói cấu hình `CHATTRANS_CFG:`.

---

## 2. Cách Build `.ipa` không cần máy Mac (hoặc qua Xcode)

### Cách A: Codemagic Mac mini M2 (`codemagic.yaml` — Khuyên dùng cho tài khoản miễn phí)
1. Đăng nhập [Codemagic](https://codemagic.io/login) bằng tài khoản GitHub (miễn phí 500 phút Mac mini M2/tháng, không cần thẻ tín dụng).
2. Chọn ứng dụng **`ChatTrans`** (`https://github.com/voduoc3370/ChatTrans.git`) → bấm **Start new build** (nhánh `main`, workflow `Build Unsigned ChatTrans IPA & Simulator XCTest`).
3. Hệ thống tự động chạy `xcodegen`, thực thi toàn bộ **17/17 bài XCTest** trên iOS Simulator, kiểm định `Info.plist`/entitlements và xuất artifact **`ChatTrans-unsigned.ipa`**.
4. Mở Codemagic bằng **Chrome/Edge trên Windows** → tải `ChatTrans-unsigned.ipa` ở khung **Artifacts** về `E:\ChatTrans\ChatTrans-unsigned.ipa`.

### Cách B: GitHub Actions (`.github/workflows/build-ipa.yml`)
- Mỗi lần push code, cổng **`Swift Core Unit Tests (Linux Fast Gate)`** tự động biên dịch và kiểm tra nhanh toàn bộ bộ XCTest cốt lõi bằng trình biên dịch Swift 6 trong ~40 giây.
- Để build `.ipa` trên GitHub Actions: vào tab **Actions** → chọn **Build Unsigned IPA** → nhấn **Run workflow** (`workflow_dispatch`). *(Lưu ý: Tài khoản GitHub miễn phí mới tạo có thể cần xác minh hồ sơ Billing với hạn mức `$0` để GitHub cấp máy ảo `macos-latest`).*

### Cách C: Build trực tiếp bằng Xcode trên macOS
```bash
brew install xcodegen
xcodegen generate
open ChatTrans.xcodeproj
```
Chọn Team ký của bạn trong **Signing & Capabilities** cho cả `ChatTransApp` và `ChatTransKeyboard`, sau đó bấm **Run (`⌘R`)** lên iPhone.

---

## 3. Hướng dẫn cài đặt chi tiết từ Windows sang iPhone (Apple ID miễn phí)

> **Hiểu đúng giới hạn của Apple ID miễn phí (Personal Team):**
> - **Giới hạn thiết bị & thời hạn:** Tối đa **3 ứng dụng sideload hoạt động cùng lúc** trên iPhone và tối đa **10 App ID mỗi 7 ngày** (`ChatTrans` gồm App chính `com.chattrans.app` + 1 Keyboard Extension `com.chattrans.app.keyboard` nên tiêu thụ **2 App ID**). Cần gia hạn lại (refresh) mỗi **7 ngày**.
> - **Giới hạn App Groups & Keychain:** Tài khoản miễn phí **không được Apple cấp quyền App Groups (`group.com.chattrans.shared`)** hay Keychain liên tiến trình; khi ký `.ipa`, Sideloadly sẽ tự động gỡ bỏ quyền App Group để iOS không chặn mở app. ChatTrans tự động phát hiện trạng thái này và chuyển sang lưu API Key trong **Keychain phần cứng riêng của từng target** kết hợp **nút `🔑` đồng bộ 1 chạm qua Clipboard cục bộ** (tự động huỷ sau 2 phút, chặn Handoff/Universal Clipboard và tự xoá trắng Clipboard ngay khi bàn phím nhận xong).

### Lựa chọn 1: Cài từ Windows bằng Sideloadly (Đơn giản & ổn định nhất)
1. Trên máy Windows:
   - Cài **iTunes** và **iCloud** bản tải trực tiếp từ trang chủ Apple *(không dùng bản Microsoft Store)*.
   - Tải và cài đặt [Sideloadly](https://sideloadly.io/).
2. Trên iPhone (iOS 16.0 trở lên):
   - Vào **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển (Developer Mode)** → gạt **Bật** → khởi động lại iPhone và bấm **Bật (Turn On)**.
3. Cắm cáp USB kết nối iPhone với máy tính Windows → bấm **Tin cậy (Trust)** trên iPhone và nhập mật mã màn hình.
4. Mở **Sideloadly** trên Windows:
   - Chọn iPhone của bạn ở ô **iDevice**.
   - Nhập email **Apple ID miễn phí** vào ô **Apple Account**.
   - Kéo thả file **`E:\ChatTrans\ChatTrans-unsigned.ipa`** vào biểu tượng **IPA**.
   - Nhấn vào **Advanced Options**:
     - Giữ tích chọn **Automatic Bundle ID** (Sideloadly sẽ tự gắn hậu tố Team của bạn theo đúng cấu trúc cha–con cho cả App và Keyboard).
     - **TUYỆT ĐỐI KHÔNG TÍCH** ô *"Remove App Extensions / PlugIns"* (nếu tích sẽ xoá mất bàn phím `ChatTransKeyboard.appex`!).
   - Nhấn **Start** (nhập mật khẩu Apple ID và mã xác thực 6 số lần đầu nếu được hỏi) và chờ báo **`Done!`**.
5. Mở khoá chứng chỉ trên iPhone:
   - Vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị (VPN & Device Management)** → chạm vào email Apple ID của bạn dưới mục *Ứng dụng nhà phát triển* → bấm **Tin cậy (Trust)**.

### Lựa chọn 2: Cài bằng SideStore / AltStore (Tự gia hạn 7 ngày ngay trên iPhone)
1. Cài **AltServer** trên Windows và cài **SideStore** hoặc **AltStore** lên iPhone theo hướng dẫn chính thức.
2. Chuyển file `ChatTrans-unsigned.ipa` sang ứng dụng **Tệp (Files)** trên iPhone.
3. Mở **SideStore / AltStore** → tab **My Apps** → chạm dấu **`+`** góc trên → chọn `ChatTrans-unsigned.ipa`.
4. Khi hộp thoại hỏi về phần mở rộng hiện ra, **BẮT BUỘC bấm `"Keep App Extensions"`** (Giữ lại App Extensions).

---

## 4. Kích hoạt Bàn phím & Nạp API Key trên iPhone (3 Bước)

1. **Thêm bàn phím:** Mở **Cài đặt → Cài đặt chung → Bàn phím → Các bàn phím → Thêm bàn phím mới...** → chọn **ChatTrans**.
2. **Cấp quyền mạng cho bàn phím:** Chạm vào dòng **ChatTrans** vừa thêm → bật **Cho phép truy cập đầy đủ (Allow Full Access)** → xác nhận **Cho phép** *(bắt buộc trên iOS để Keyboard Extension được phép gọi HTTPS tới Gemini API và đọc Clipboard khi bật Ngữ cảnh)*.
3. **Nạp Gemini API Key:**
   - **Cách 1 (Từ App chính ChatTrans):** Mở app **ChatTrans**, dán API Key (`AIza...`), chọn **Nhanh (`3.5-lite`)** hoặc **Chất lượng (`3.8-flash`)**, bấm **Test API** để xem thời gian phản hồi thực tế (ms) và bản dịch mẫu → bấm **Save**. Nếu dòng trạng thái báo *Free Apple ID*, bấm thêm nút **"Copy cấu hình sang Bàn phím (Free Apple ID)"** → mở một ô chat bất kỳ → bấm **🌐** sang bàn phím **ChatTrans** → chạm nút **`🔑`** trên thanh trên cùng (bàn phím báo *"Đã lưu Key & Model"* và tự xoá trắng Clipboard).
   - **Cách 2 (Trực tiếp trong bàn phím, không cần mở App chính):** Copy thẳng mã `AIza...` từ Google AI Studio → mở bàn phím **ChatTrans** → chạm nút **`🔑`** là xong!

---

## 5. Cách sử dụng hằng ngày & Bảo vệ an toàn văn bản

- **Dịch tại chỗ 1 chạm:** Gõ tiếng Việt bằng bàn phím gốc iOS (hoặc bôi đen riêng một cụm từ cần dịch) → bấm **🌐** sang ChatTrans → chạm **Tự nhiên**, **Thân mật**, hoặc **Lịch sự**.
- **Ngữ cảnh hội thoại (`Ngữ cảnh`):** Copy tin nhắn tiếng Anh/Việt mà người kia vừa gửi → chạm nút **`Ngữ cảnh`** (sáng màu xanh) → gõ câu trả lời của bạn → bấm dịch. AI chỉ dùng tin nhắn kia để hiểu chủ đề/đại từ xưng hô chứ không dịch nhầm phần ngữ cảnh.
- **Đổi nhanh Model trên bàn phím:** Chạm nút **`⚡3.5-lite` / `✨3.8`** ngay trên thanh trạng thái của bàn phím.
- **Dán & Dịch (`Dán & Dịch`):** Khi ô chat đang trống hoàn toàn, chạm **`Dán & Dịch`** để dịch thẳng câu tiếng Việt trong Clipboard và điền vào ô chat (từ chối ghi đè nếu ô chat đang có chữ).
- **Hoàn tác 1 chạm (`Hoàn tác`):** Khôi phục nguyên vẹn bản nháp tiếng Việt trước khi dịch.
- **Chống mất chữ tuyệt đối:** Nếu mất mạng, lỗi API/quota/timeout, hoặc nếu trong lúc chờ AI phản hồi bạn đã **di chuyển con trỏ / gõ sửa thêm chữ**, ChatTrans tự động huỷ thao tác chèn để không bao giờ xoá nhầm văn bản của bạn.

---

## 6. Bảng phân tách kiểm chứng: Đã xác nhận trên CI vs Cần kiểm tra trên iPhone thật

| Hạng mục | Trạng thái trên CI (`Xcode 27.2 macOS M2` + `Swift 6 Linux`) | Cần kiểm tra thực tế trên iPhone |
|---|---|---|
| Biên dịch `ChatTransApp`, `ChatTransKeyboard` (`APPLICATION_EXTENSION_API_ONLY=YES`), `ChatTransTests` | **ĐÃ KIỂM CHỨNG** (0 lỗi biên dịch trên Xcode 27.2 & Swift 6.0) | Không cần kiểm tra lại |
| Khởi chạy vòng đời `UIScene` (`SceneDelegate`) trên iOS 27.2 Simulator | **ĐÃ KIỂM CHỨNG** (`ChatTransApp` khởi chạy thành công làm `TEST_HOST`) | Mở app `ChatTrans` trên iPhone sau khi sideload |
| 17/17 bài Unit Test XCTest (tạo payload Gemini, lọc `thought: true`, cắt dấu ngoặc, xử lý lỗi 400/401/403/404/429/5xx/timeout/offline, huỷ task, Keychain CRUD + tombstone, chống lệch con trỏ, bôi đen `selectedText`, `Dán & Dịch`, `Hoàn tác`) | **ĐÃ KIỂM CHỨNG** (`Executed 17 tests, with 0 failures in 0.451s`) | Không cần kiểm tra lại logic đơn vị |
| Cấu trúc gói `ChatTrans-unsigned.ipa`, `PlugIns/ChatTransKeyboard.appex`, `Info.plist` (`RequestsOpenAccess=true`, `com.apple.keyboard-service`, bundle ID cha–con) & `.entitlements` | **ĐÃ KIỂM CHỨNG** (`plutil -lint` & script Python `plistlib` PASS 100%) | Cài đặt qua Sideloadly / SideStore / AltStore với Apple ID miễn phí (đảm bảo không tích xoá App Extensions) |
| Bật `Allow Full Access`, nạp API Key qua nút `🔑` vào Keychain thực tế trên thiết bị và gọi Gemini API thật (`gemini-3.5-flash-lite` / `gemini-3.8-flash`) | Mô phỏng qua `StubURLProtocol` & Simulator Keychain trên CI | **CẦN KIỂM TRA TRÊN IPHONE THẬT** (nhập API Key thật, bấm `Test API` đo độ trễ ms và dịch thử trong Zalo/Messenger/iMessage) |
| Tương tác XPC `UITextDocumentProxy` (`deleteBackward()` / `insertText()`) trên các ô nhập đặc thù của từng ứng dụng chat bên thứ ba | Đã kiểm thử qua `FakeTextDocumentProxy` & `ParagraphScopedFakeProxy` | **CẦN KIỂM TRA TRÊN IPHONE THẬT** (thử dịch câu có dấu tiếng Việt + Emoji + xuống dòng và bấm `Hoàn tác` trong app chat thực tế) |
