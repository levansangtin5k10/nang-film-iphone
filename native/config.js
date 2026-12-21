// Cấu hình mua trong app. Điền sau khi tạo tài khoản RevenueCat (xem HUONG-DAN.md, bước 5).
// Khóa "public SDK key" của RevenueCat được phép nằm trong app, không phải bí mật.
export const REVENUECAT_IOS_KEY = '';      // dạng appl_xxxxxxxx
export const REVENUECAT_ANDROID_KEY = '';  // dạng goog_xxxxxxxx

// Tên quyền lợi (entitlement) trong RevenueCat. Mua gói nào cũng mở quyền này.
export const ENTITLEMENT = 'pro';

// Mã gói trong Offering "default" của RevenueCat, khớp với nút data-plan trong màn hình Pro.
//   y = Theo năm (có dùng thử 7 ngày), l = Mua một lần (trọn đời)
export const PACKAGES = { y: '$rc_annual', l: '$rc_lifetime', m: '$rc_monthly' };

// Trang chính sách bắt buộc phải có link trong màn hình mua (Apple 3.1.2).
export const PRIVACY_URL = 'https://nangfilm.app/privacy';
export const TERMS_URL = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';
