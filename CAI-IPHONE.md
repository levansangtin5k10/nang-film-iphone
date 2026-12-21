# Cài Nắng Film lên iPhone của Sang (chưa cần lên App Store)

Cách này **miễn phí**, chỉ cần máy Windows, iPhone, cáp sạc và một Apple ID bình thường.
Có một hạn chế: app chỉ chạy được **7 ngày**, sau đó phải cắm iPhone vào máy và cài lại (mất 1 phút). Ảnh trong Cuộn film vẫn còn nếu cài đè bằng cùng Apple ID.

Tổng quan có 3 phần:
1. Đưa mã app lên **GitHub** (một kho chứa mã, miễn phí).
2. Cho **Codemagic** (dịch vụ có máy Mac trên mạng, miễn phí 500 phút/tháng) build ra file `NangFilm.ipa`.
3. Dùng **Sideloadly** trên Windows để cài file đó lên iPhone.

Lần đầu mất khoảng 30 đến 45 phút. Các lần sau chỉ còn khoảng 10 phút.

---

## Phần 1. Đưa mã lên GitHub (làm 1 lần)

1. (Đã làm sẵn: Claude đã đưa mã lên kho riêng tư `nang-film-iphone`. Bỏ qua phần 1, làm từ phần 2.)
2. Vào **github.com**, bấm **Sign up** để tạo tài khoản (nếu chưa có). Xác nhận email.
3. Bấm dấu **+** góc trên bên phải, chọn **New repository**.
   - Repository name: `nang-film-iphone`
   - Chọn **Private** (riêng tư, người khác không xem được).
   - Bấm **Create repository**.
4. Trong trang kho vừa tạo, bấm dòng chữ **uploading an existing file**.
5. Mở thư mục `D:\NangFilm-iphone`, bấm **Ctrl+A** chọn tất cả, **kéo thả** vào trang GitHub. Chờ tải xong (khoảng 40 file).
6. Kéo xuống dưới, bấm **Commit changes**.

Kiểm tra: trang kho phải thấy các mục `ios`, `native`, `scripts`, `web-src` và file `codemagic.yaml`.

## Phần 2. Build file .ipa bằng Codemagic

1. Vào **codemagic.io**, bấm **Sign up**, chọn **Sign up with GitHub**, cho phép Codemagic truy cập GitHub.
2. Khi được hỏi, chọn loại tài khoản **Personal** (cá nhân).
3. Bấm **Add application** > chọn **GitHub** > chọn kho `nang-film-iphone`. Nếu không thấy kho, bấm link cấp quyền cho Codemagic xem kho riêng tư rồi chọn lại.
4. Khi hỏi loại dự án, chọn **Other** (hoặc **Ionic/Capacitor** nếu có). Codemagic sẽ tự đọc file `codemagic.yaml`.
5. Bấm **Start new build**, ở mục Workflow chọn **iPhone (cài riêng, chưa ký)**, bấm **Start new build**.
6. Chờ khoảng 10 đến 15 phút. Khi có dấu tích xanh, kéo xuống mục **Artifacts** và tải **NangFilm.ipa** về máy.

Nếu build báo đỏ: bấm vào bước bị đỏ, chép vài dòng cuối gửi cho Claude để sửa.

## Phần 3. Cài lên iPhone bằng Sideloadly

### 3.1 Chuẩn bị Windows (làm 1 lần)

1. Nếu máy đã có **iTunes** hoặc **iCloud** cài từ **Microsoft Store**, gỡ chúng ra trước (Settings > Apps).
2. Cài **iTunes bản tải từ web của Apple** và **iCloud bản web**. Trang sideloadly.io có link tải sẵn (bản 64-bit). Không dùng bản Microsoft Store vì Sideloadly sẽ không nhận iPhone.
3. Tải **Sideloadly** ở **sideloadly.io** (chọn bản Windows 64-bit), cài đặt.

### 3.2 Cài app

1. Cắm iPhone vào máy bằng cáp. Trên iPhone, nếu hỏi **Tin cậy máy tính này?**, bấm **Tin cậy** và nhập mật khẩu.
2. Mở Sideloadly. Ô **iDevice** phải hiện tên iPhone của Sang.
3. Kéo file **NangFilm.ipa** vào ô có hình chữ IPA.
4. Ô **Apple account**: nhập Apple ID (email). Có thể dùng Apple ID đang dùng trên iPhone, hoặc tạo một Apple ID phụ cho an tâm.
5. Bấm **Start**. Nhập mật khẩu Apple ID, nếu có mã xác minh 2 bước gửi về iPhone thì nhập mã đó.
6. Chờ đến khi Sideloadly báo **Done**.

### 3.3 Mở khóa trên iPhone (làm 1 lần)

1. **Bật Developer Mode** (iOS 16 trở lên): Cài đặt > **Quyền riêng tư & Bảo mật** > kéo xuống cuối > **Chế độ nhà phát triển** > bật > iPhone khởi động lại > sau khi mở máy, bấm **Bật** lần nữa và nhập mật mã.
   (Mục này chỉ xuất hiện sau khi đã cài app ở bước 3.2.)
2. **Tin cậy nhà phát triển**: Cài đặt > **Cài đặt chung** > **Quản lý VPN & Thiết bị** > bấm vào email Apple ID vừa dùng > **Tin cậy**.
3. Mở app **Nắng Film** trên màn hình chính. Lần đầu bấm Chụp, app xin quyền máy ảnh: bấm **Cho phép**. Lần đầu lưu ảnh, app xin quyền thư viện Ảnh: bấm **Cho phép**.

## Sau 7 ngày

App sẽ không mở được nữa. Cắm iPhone vào máy, mở Sideloadly, kéo lại đúng file `.ipa` cũ, cùng Apple ID, bấm **Start**. Dữ liệu trong app vẫn giữ.

Muốn đỡ phải nhớ: trong Sideloadly bấm **Advanced options**, bật **Automatically refresh** khi cài. Sideloadly sẽ tự gia hạn mỗi khi iPhone cắm vào máy (hoặc chung Wi-Fi với máy đang mở Sideloadly).

## Khi app web có bản mới

1. Lấy bản mới nhất của `index.html` (và các file đi kèm) chép đè vào thư mục `web-src` trên GitHub: vào thư mục `web-src` trong kho > **Add file** > **Upload files** > kéo file mới vào > **Commit changes**.
2. Vào Codemagic chạy lại build **iPhone (cài riêng, chưa ký)**, tải `.ipa` mới.
3. Cài đè bằng Sideloadly như phần 3.2, cùng Apple ID.

## Câu hỏi thường gặp

- **Pro có dùng được không?** Có. Bản cài riêng chưa nối với cửa hàng, nên bấm Mua là mở Pro ngay trên máy, không mất tiền.
- **Có mất phí gì không?** Không. GitHub, Codemagic (500 phút/tháng) và Sideloadly đều miễn phí. Apple ID miễn phí giới hạn tối đa 3 app tự cài cùng lúc.
- **Sideloadly báo không thấy iPhone?** Kiểm tra lại iTunes đúng bản web, đã bấm Tin cậy trên iPhone, thử cáp khác.
- **Báo lỗi về Apple ID / mật khẩu?** Đảm bảo nhập đúng, đã nhập mã xác minh 2 bước. Nếu vẫn lỗi, thử Apple ID phụ.
