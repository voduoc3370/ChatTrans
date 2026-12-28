# ChatTrans — iOS Context-Aware Vietnamese → English Chat Keyboard

**ChatTrans** là bàn phím tiện ích iOS gọn nhẹ (~180pt, 100% Swift thuần + UIKit + `URLSession`, 0 thư viện bên thứ ba, RAM << 50MB) giúp dịch câu chat tiếng Việt sang tiếng Anh đời thường như người bản xứ chỉ với **1 chạm**.

> **Triết lý thiết kế:** Không làm lại bàn phím QWERTY/Telex. Bạn gõ tiếng Việt siêu mượt trên bàn phím gốc của iOS → bấm nút **🌐 (Globe)** sang **ChatTrans** → chạm **Tự nhiên / Thân mật / Lịch sự** để thay thế ngay tại chỗ.

---

## 1. Lấy Gemini API Key miễn phí

1. Truy cập [Google AI Studio — API Keys](https://aistudio.google.com/apikey) và đăng nhập tài khoản Google.
2. Nhấn **Create API key** → sao chép chuỗi key có dạng `AIza...`.
3. **Bảo mật:** Không bao giờ chia sẻ hoặc commit API Key lên GitHub. ChatTrans gửi key qua header `x-goog-api-key` với phiên `URLSessionConfiguration.ephemeral` (không lưu cache xuống ổ đĩa, không ghi log tin nhắn hay key).

---

## 2. Cách Build `.ipa` (Không cần máy Mac hoặc dùng Xcode)

### Cách A: Tự động trên GitHub Actions (Khuyên dùng cho máy Windows)
1. Push mã nguồn lên GitHub repository (khuyên dùng **Private repo**).
2. Vào tab **Actions** → chọn workflow **Build Unsigned IPA** → nhấn **Run workflow**.
3. Workflow tự động chạy `xcodegen`, thực thi toàn bộ bộ `XCTest` trên iOS Simulator, kiểm tra cấu trúc `Info.plist`/entitlements và đóng gói `ChatTrans-unsigned.ipa`.
4. Tải artifact **`ChatTrans-unsigned-ipa`** về máy Windows và giải nén lấy file `ChatTrans-unsigned.ipa`.

### Cách B: Build trực tiếp bằng Xcode trên macOS
```bash
brew install xcodegen
xcodegen generate
open ChatTrans.xcodeproj
```
Chọn Team ký của bạn trong tab **Signing & Capabilities** cho cả 2 target `ChatTransApp` và `ChatTransKeyboard`, sau đó bấm **Run (`⌘R`)** lên iPhone.

---

## 3. Hướng dẫn cài đặt chi tiết từ Windows sang iPhone (Apple ID miễn phí)

> **Lưu ý quan trọng về giới hạn Apple ID miễn phí (Personal Team):**
> - Tài khoản Apple miễn phí cho phép tối đa **3 ứng dụng sideload hoạt động cùng lúc** và tối đa **10 App ID mỗi 7 ngày** (`ChatTrans` gồm App chính + 1 Keyboard Extension nên dùng **2 App ID**). Chứng chỉ cần gia hạn (refresh) mỗi **7 ngày**.
> - Apple **không cấp quyền App Groups (`group.com.chattrans.shared`)** cho tài khoản miễn phí; các công cụ như Sideloadly sẽ tự lược bỏ quyền App Group để app không bị văng khi mở. Vì vậy ChatTrans đã tích hợp sẵn **nút `🔑` lưu cấu hình 1 chạm qua Clipboard ngay trên bàn phím** (lưu vào Keychain riêng của Keyboard và tự xoá Clipboard ngay sau khi nhận).

### Lựa chọn 1: Cài bằng Sideloadly trên Windows (Đơn giản nhất)
1. Trên Windows, cài đặt **iTunes** và **iCloud** (bản tải trực tiếp từ Apple, *không* dùng bản Microsoft Store) + tải [Sideloadly](https://sideloadly.io/).
2. Trên iPhone: vào **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển (Developer Mode)** → **Bật** và khởi động lại máy.
3. Cắm cáp iPhone vào Windows, nhấn **Tin cậy (Trust)** trên màn hình iPhone.
4. Mở **Sideloadly**:
   - Kéo thả file `ChatTrans-unsigned.ipa` vào ô IPA.
   - Nhập Apple ID miễn phí của bạn.
   - Mở **Advanced Options**: **ĐẢM BẢO KHÔNG TÍCH** ô *"Remove App Extensions / PlugIns"* (nếu tích sẽ mất bàn phím!). Giữ mặc định *Automatic Bundle ID*.
   - Nhấn **Start** và nhập mã 2FA nếu được hỏi.
5. Sau khi cài xong, trên iPhone vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → chọn email Apple ID của bạn → nhấn **Tin cậy (Trust)**.

### Lựa chọn 2: Cài bằng SideStore / AltStore (Tự gia hạn 7 ngày trên iPhone)
1. Cài AltServer trên Windows, cài AltStore hoặc SideStore lên iPhone theo hướng dẫn chính thức.
2. Gửi file `ChatTrans-unsigned.ipa` sang tệp (Files) trên iPhone.
3. Mở **SideStore / AltStore** → tab **My Apps** → bấm dấu **`+`** → chọn `ChatTrans-unsigned.ipa`.
4. Khi hộp thoại hỏi về App Extensions hiện ra, **BẮT BUỘC chọn `"Keep App Extensions"`** (Giữ lại phần mở rộng).

---

## 4. Kích hoạt Bàn phím & Nạp API Key trên iPhone

1. Mở **Cài đặt (Settings) → Cài đặt chung (General) → Bàn phím (Keyboard) → Các bàn phím (Keyboards) → Thêm bàn phím mới (Add New Keyboard...)** → chọn **ChatTrans**.
2. Chạm vào dòng **ChatTrans** vừa thêm → **Bật `Cho phép truy cập đầy đủ` (Allow Full Access)** → xác nhận **Cho phép** *(bắt buộc trên iOS để bàn phím mở được kết nối HTTPS tới Gemini API và đọc Clipboard khi bạn bật Ngữ cảnh)*.
3. **Nạp API Key & chọn Model:**
   - Mở app **ChatTrans**, dán Gemini API Key (`AIza...`), chọn preset **Nhanh (`gemini-3.5-flash-lite`)** hoặc **Chất lượng (`gemini-3.8-flash`)** (hoặc tự gõ tên model bất kỳ), bấm **Test API** để kiểm tra tốc độ thực tế rồi bấm **Save**.
   - Nếu dòng trạng thái báo **App Group hoạt động** (chứng chỉ trả phí): bàn phím đã tự nhận ngay.
   - Nếu dòng trạng thái báo **Free Apple ID**: bấm nút **"Copy cấu hình sang Bàn phím"** (dữ liệu chỉ lưu cục bộ trên máy và tự huỷ sau 2 phút) → mở bất kỳ ô chat nào → bấm 🌐 sang bàn phím **ChatTrans** → chạm nút **`🔑`** trên góc phải thanh trên cùng (bàn phím sẽ lưu vào Keychain riêng và tự xoá trắng Clipboard ngay lập tức). *(Mẹo: Bạn cũng có thể copy thẳng mã `AIza...` từ Safari rồi bấm `🔑` trên bàn phím mà không cần mở app chính).*

---

## 5. Cách sử dụng khi nhắn tin (Messenger, Zalo, iMessage, Telegram...)

- **Dịch nhanh 1 chạm:** Gõ tiếng Việt bằng bàn phím gốc → bấm **🌐** sang ChatTrans → chạm **Tự nhiên**, **Thân mật**, hoặc **Lịch sự**.
- **Hiểu ngữ cảnh người kia vừa nhắn:** Copy tin nhắn của đối phương trước → bật nút **`Ngữ cảnh (Clipboard)`** (màu xanh) → gõ câu trả lời tiếng Việt → bấm dịch. AI sẽ dùng tin nhắn kia để chọn đúng đại từ/ngữ cảnh mà không dịch nhầm phần ngữ cảnh.
- **Đổi nhanh Model ngay trên bàn phím:** Chạm nút **`⚡3.5-lite` / `✨3.8`** trên thanh đầu để chuyển tức thì giữa `gemini-3.5-flash-lite` và `gemini-3.8-flash`.
- **Dán & Dịch:** Khi ô chat đang trống, chạm **`Dán & Dịch`** để dịch thẳng câu tiếng Việt đang có trong Clipboard và chèn vào ô chat (nếu ô chat đang có chữ, bàn phím sẽ báo *"Ô nhập chưa trống"* để bảo vệ nháp của bạn).
- **Hoàn tác an toàn (`Hoàn tác`):** 1 chạm khôi phục lại câu tiếng Việt gốc vừa dịch. Nếu trong lúc chờ mạng bạn đã di chuyển con trỏ hoặc sửa chữ, bàn phím sẽ tự động huỷ chèn để **không bao giờ xoá nhầm nội dung đang gõ**.
