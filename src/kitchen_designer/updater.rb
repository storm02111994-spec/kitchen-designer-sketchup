# encoding: UTF-8
# Cập nhật plugin: kiểm tra online qua file update.json hoặc cài từ file .rbz
#
# Định dạng update.json đặt trên máy chủ (GitHub, Google Drive link trực tiếp, web riêng...):
#   {
#     "version": "1.2.0",
#     "url": "https://.../KitchenDesigner_v1.2.0.rbz",
#     "notes": "- Thêm tủ góc L\n- Sửa lỗi ..."
#   }
require 'json'
require 'tmpdir'

module KitchenDesigner
  module Updater
    PREF_SECTION = 'KitchenDesigner'.freeze
    # Repo GitHub phát hành plugin. update.json nằm ở nhánh main,
    # file .rbz nằm trong GitHub Releases. Có thể đổi trong menu "Nguồn cập nhật...".
    GITHUB_REPO = 'storm02111994-spec/kitchen-designer-sketchup'.freeze
    DEFAULT_MANIFEST_URL = "https://raw.githubusercontent.com/#{GITHUB_REPO}/main/update.json".freeze

    def self.manifest_url
      url = Sketchup.read_default(PREF_SECTION, 'update_url', '').to_s.strip
      url.empty? ? DEFAULT_MANIFEST_URL : url
    end

    def self.newer?(remote, local = VERSION)
      Gem::Version.new(remote.to_s) > Gem::Version.new(local.to_s)
    rescue ArgumentError
      false
    end

    # GET có tự đi theo chuyển hướng (GitHub Releases trả về 302)
    def self.http_get(url, hops = 0, &done)
      req = Sketchup::Http::Request.new(url, Sketchup::Http::GET)
      req.headers = { 'User-Agent' => "KitchenDesigner/#{VERSION}" }
      (@pending ||= []) << req # giữ tham chiếu để không bị thu hồi bộ nhớ
      req.start do |r, res|
        @pending.delete(r)
        loc = res.headers && (res.headers['Location'] || res.headers['location'])
        if [301, 302, 303, 307, 308].include?(res.status_code) && loc && hops < 5
          http_get(loc, hops + 1, &done)
        else
          done.call(res)
        end
      end
    end

    # silent = true: chỉ báo khi có bản mới (dùng cho kiểm tra lúc khởi động)
    def self.check(silent = false)
      url = manifest_url
      if url.empty?
        configure unless silent
        return
      end
      http_get(url) do |res|
        if res.status_code != 200
          UI.messagebox("Không kiểm tra được cập nhật (HTTP #{res.status_code}).") unless silent
          next
        end
        begin
          info = JSON.parse(res.body.to_s.dup.force_encoding('UTF-8').sub(/\A﻿/, ''))
        rescue JSON::ParserError
          UI.messagebox('File update.json không hợp lệ.') unless silent
          next
        end
        Sketchup.write_default(PREF_SECTION, 'last_check', Time.now.to_i)
        if newer?(info['version'])
          msg = "Đã có phiên bản mới #{info['version']} (đang dùng #{VERSION}).\n\n" \
                "#{info['notes']}\n\nTải và cài đặt ngay?"
          download_and_install(info['url'], info['version']) if UI.messagebox(msg, MB_YESNO) == IDYES
        elsif !silent
          UI.messagebox("Bạn đang dùng phiên bản mới nhất (#{VERSION}).")
        end
      end
    end

    def self.download_and_install(url, version)
      if url.to_s.empty?
        UI.messagebox('update.json thiếu trường "url".')
        return
      end
      Sketchup.status_text = "Kitchen Designer: đang tải bản #{version}..."
      http_get(url) do |res|
        if res.status_code != 200 || res.body.to_s.bytesize < 100
          UI.messagebox("Tải bản cập nhật thất bại (HTTP #{res.status_code}).")
          next
        end
        path = File.join(Dir.tmpdir, "KitchenDesigner_#{version}.rbz")
        File.binwrite(path, res.body)
        install(path)
      end
    end

    def self.install(path)
      Sketchup.install_from_archive(path, false)
      UI.messagebox("Đã cài đặt bản cập nhật.\nHãy khởi động lại SketchUp để áp dụng.")
    rescue Interrupt
      nil # người dùng bấm Hủy ở hộp xác nhận của SketchUp
    rescue StandardError => e
      UI.messagebox("Cài đặt thất bại: #{e.message}")
    end

    def self.install_from_file
      path = UI.openpanel('Chọn file cập nhật Kitchen Designer', '', 'Plugin SketchUp|*.rbz||')
      install(path) if path
    end

    def self.configure
      auto = Sketchup.read_default(PREF_SECTION, 'auto_check', true) ? 'Có' : 'Không'
      res = UI.inputbox(['Đường dẫn update.json (để trống = mặc định)', 'Tự kiểm tra khi mở SketchUp'],
                        [Sketchup.read_default(PREF_SECTION, 'update_url', '').to_s, auto], ['', 'Có|Không'], 'Nguồn cập nhật')
      return unless res
      Sketchup.write_default(PREF_SECTION, 'update_url', res[0].to_s.strip)
      Sketchup.write_default(PREF_SECTION, 'auto_check', res[1] == 'Có')
    end

    # Tự kiểm tra tối đa 1 lần/ngày, im lặng nếu không có bản mới
    def self.auto_check
      return if manifest_url.empty?
      return unless Sketchup.read_default(PREF_SECTION, 'auto_check', true)
      last = Sketchup.read_default(PREF_SECTION, 'last_check', 0).to_i
      return if Time.now.to_i - last < 86_400
      UI.start_timer(15, false) { check(true) }
    end
  end
end
