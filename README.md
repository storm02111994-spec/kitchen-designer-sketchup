# Kitchen Designer – Plugin vẽ tủ bếp cho SketchUp

Vẽ nhanh tủ bếp 3D trong SketchUp (thử trên SketchUp 2024): tủ dưới, tủ trên, tủ cao, tủ ngăn kéo,
tủ chậu rửa, tủ góc chữ L và quả trám (trên/dưới, góc trái/phải), dãy tủ tự động kèm mặt đá,
sửa tủ theo thông số và xuất danh sách cắt ván (CSV).

- Hậu: hậu âm (chỉnh độ âm vào, rãnh soi), hậu phủ sau lưng, hoặc không hậu.
- Ngăn kéo: chia cao từng ngăn, sâu hộc, cao thành hộc, dày ván hộc/đáy, khe ray.

![Ảnh chạy thử](docs/anh_chay_thu.png)

## Cài đặt

1. Tải file `KitchenDesigner_vX.Y.Z.rbz` mới nhất ở mục **Releases**.
2. SketchUp → *Extensions → Extension Manager → Install Extension* → chọn file `.rbz`.
3. Dùng trong menu *Extensions → Kitchen Designer* hoặc thanh công cụ **Kitchen Designer**.

## Cập nhật

Bấm nút **Kiểm tra cập nhật** trên thanh công cụ (hoặc trong menu). Plugin đọc `update.json`
ở repo này, nếu có bản mới sẽ tải và cài, sau đó khởi động lại SketchUp.

## Phát triển

| File | Nội dung |
|---|---|
| `src/kitchen_designer.rb` | Đăng ký extension |
| `src/kitchen_designer/main.rb` | Dựng hình tủ, mặt đá, danh sách cắt, menu |
| `src/kitchen_designer/dialog.html` | Hộp thoại thông số |
| `src/kitchen_designer/updater.rb` | Kiểm tra / cài bản cập nhật |
| `src/kitchen_designer/version.rb` | Số phiên bản |

- `.\build.ps1 -Install` – đóng gói vào `dist\` và cài vào SketchUp 2024 trên máy.
- `.\release.ps1 -Notes "..."` – phát hành bản mới (tăng `VERSION` trước).
