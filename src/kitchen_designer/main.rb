# encoding: UTF-8
require 'sketchup.rb'
require 'json'
require 'cgi'
require_relative 'version'
require_relative 'updater'
require_relative 'builder'

module KitchenDesigner
  PLUGIN_DIR = File.dirname(__FILE__).freeze

  # ---------------------------------------------------------------------------
  # Vật liệu
  # ---------------------------------------------------------------------------
  def self.material(name, hex)
    hex = '#cccccc' unless hex.to_s =~ /\A#[0-9a-fA-F]{6}\z/
    mats = Sketchup.active_model.materials
    full = "#{name} #{hex.downcase}"
    mat = mats[full]
    unless mat
      mat = mats.add(full)
      r, g, b = hex.delete('#').scan(/../).map { |s| s.to_i(16) }
      mat.color = Sketchup::Color.new(r, g, b)
    end
    mat
  end

  def self.materials_for(p)
    {
      carcass: material('KD Thân tủ', p['carcass_color']),
      door:    material('KD Cánh', p['door_color']),
      handle:  material('KD Tay nắm', '#a8a8a8'),
      stone:   material('KD Mặt đá', p['stone_color'])
    }
  end

  def self.label(p)
    name = TYPE_NAMES[p['type']] || 'Tủ'
    if p['type'] == 'run'
      "#{name} #{p['run_length'].to_i}"
    elsif p['type'].to_s.start_with?('corner')
      shape = p['corner_shape'] == 'diamond' ? 'quả trám' : 'chữ L'
      side = p['corner_side'] == 'right' ? 'phải' : 'trái'
      "#{name} #{shape} #{side} #{p['corner_a'].to_i}x#{p['corner_b'].to_i}x#{p['height'].to_i}"
    else
      "#{name} #{p['width'].to_i}x#{p['height'].to_i}x#{p['depth'].to_i}"
    end
  end

  # ---------------------------------------------------------------------------
  # Tạo / dựng lại định nghĩa component
  # ---------------------------------------------------------------------------
  def self.new_definition(p)
    defn = Sketchup.active_model.definitions.add(label(p))
    build_into(defn, p)
    defn
  end

  def self.build_into(defn, p)
    mats = materials_for(p)
    if p['type'] == 'run'
      build_run(defn.entities, p, mats)
    else
      Builder.new(defn.entities, p, mats).build
    end
    defn.set_attribute(DICT, 'params', p.to_json)
    defn.description = label(p)
  end

  # Dãy tủ: chia đều chiều dài thành các module, thêm tủ trên và mặt đá
  def self.build_run(ents, p, mats)
    len = p['run_length'].to_f
    mmax = [p['module_max'].to_f, 200].max
    n = [(len / mmax).ceil, 1].max
    mw = (len / n).floor
    widths = Array.new(n, mw)
    widths[-1] += len - mw * n

    d = p['depth'].to_f
    wd = p['wall_depth'].to_f
    x = 0.0
    widths.each do |w|
      doors = w >= 600 ? 2 : 1
      bp = p.merge('type' => 'base', 'width' => w, 'doors' => doors)
      ents.add_instance(new_definition(bp), Geom::Transformation.translation([x.mm, 0, 0]))
      if p['with_wall']
        wp = p.merge('type' => 'wall', 'width' => w, 'height' => p['wall_height'],
                     'depth' => wd, 'doors' => doors)
        ents.add_instance(new_definition(wp), Geom::Transformation.translation([x.mm, (d - wd).mm, 0]))
      end
      x += w
    end

    return unless p['countertop']
    dt = p['door_thickness'].to_f
    ov = p['top_overhang'].to_f
    Builder.new(ents, p, mats).panel('Mặt đá', 0, -(dt + ov), p['height'].to_f, len,
                                     d + dt + ov, p['top_thickness'].to_f, mats[:stone], 'top')
  end

  def self.valid_params?(p)
    t = p['thickness'].to_f
    d = p['depth'].to_f
    if p['type'] == 'run'
      return 'Chiều dài dãy tủ phải >= 300 mm.' if p['run_length'].to_f < 300
    elsif p['type'].to_s.start_with?('corner')
      min = d + (p['corner_shape'] == 'diamond' ? 100 : 150)
      if p['corner_a'].to_f < min || p['corner_b'].to_f < min
        return "Hai cạnh tủ góc phải lớn hơn chiều sâu ít nhất #{(min - d).to_i} mm (tối thiểu #{min.to_i} mm)."
      end
    elsif p['width'].to_f < 2 * t + 50
      return 'Chiều rộng quá nhỏ so với độ dày ván.'
    end
    return 'Chiều cao quá nhỏ.' if p['height'].to_f < 150
    return 'Chiều sâu quá nhỏ.' if d < 100
    if p['back_type'] == 'inset' && p['back_inset'].to_f + p['back_thickness'].to_f > d / 3
      return 'Hậu âm vào quá sâu so với chiều sâu tủ.'
    end
    if p['back_groove'].to_f >= t
      return 'Rãnh soi hậu phải nhỏ hơn độ dày ván thân.'
    end
    nil
  end

  def self.create_and_place(p)
    model = Sketchup.active_model
    model.start_operation('Tạo tủ bếp', true)
    defn = new_definition(p)
    model.commit_operation
    model.place_component(defn, false)
  rescue StandardError => e
    model.abort_operation
    UI.messagebox("Lỗi khi tạo tủ: #{e.message}")
  end

  def self.rebuild(inst, p)
    model = Sketchup.active_model
    model.start_operation('Sửa tủ bếp', true)
    defn = inst.definition
    defn.entities.clear!
    build_into(defn, p)
    model.commit_operation
  rescue StandardError => e
    model.abort_operation
    UI.messagebox("Lỗi khi sửa tủ: #{e.message}")
  end

  def self.selected_cabinet
    sel = Sketchup.active_model.selection
    return nil unless sel.length == 1
    e = sel.first
    return nil unless e.is_a?(Sketchup::ComponentInstance)
    e.definition.get_attribute(DICT, 'params') ? e : nil
  end

  # ---------------------------------------------------------------------------
  # Hộp thoại thông số
  # ---------------------------------------------------------------------------
  def self.open_dialog(edit_inst = nil)
    params = DEFAULTS.merge(@last || {})
    if edit_inst
      begin
        params = DEFAULTS.merge(JSON.parse(edit_inst.definition.get_attribute(DICT, 'params')))
      rescue JSON::ParserError
        nil
      end
    end

    @dialog.close if @dialog && @dialog.visible?
    dlg = UI::HtmlDialog.new(
      dialog_title: edit_inst ? 'Sửa tủ bếp' : 'Tạo tủ bếp',
      preferences_key: 'KitchenDesigner.Dialog',
      width: 460, height: 760, resizable: true,
      style: UI::HtmlDialog::STYLE_DIALOG
    )
    dlg.set_file(File.join(PLUGIN_DIR, 'dialog.html'))

    dlg.add_action_callback('ready') do |_ctx|
      dlg.execute_script("init(#{params.to_json}, #{edit_inst ? 'true' : 'false'})")
    end

    dlg.add_action_callback('submit') do |_ctx, json|
      p = DEFAULTS.merge(JSON.parse(json))
      err = valid_params?(p)
      if err
        UI.messagebox(err)
      else
        @last = p
        dlg.close
        if edit_inst && edit_inst.valid?
          rebuild(edit_inst, p)
        else
          create_and_place(p)
        end
      end
    end

    dlg.add_action_callback('cancel') { |_ctx| dlg.close }
    dlg.show
    @dialog = dlg
  end

  def self.edit_selected
    inst = selected_cabinet
    if inst
      open_dialog(inst)
    else
      UI.messagebox('Hãy chọn đúng 1 tủ được tạo bởi Kitchen Designer.')
    end
  end

  # ---------------------------------------------------------------------------
  # Mặt đá cho các tủ đang chọn
  # ---------------------------------------------------------------------------
  def self.add_countertop
    model = Sketchup.active_model
    sel = model.selection
    if sel.empty?
      UI.messagebox('Hãy chọn các tủ dưới cần đặt mặt đá.')
      return
    end
    bb = Geom::BoundingBox.new
    sel.each { |e| bb.add(e.bounds) if e.respond_to?(:bounds) }
    p = DEFAULTS.merge(@last || {})

    prompts = ['Dày mặt đá (mm)', 'Đua ra phía trước (mm)']
    res = UI.inputbox(prompts, [p['top_thickness'].to_i, p['top_overhang'].to_i], 'Mặt đá')
    return unless res
    th = res[0].to_f
    ov = res[1].to_f

    model.start_operation('Thêm mặt đá', true)
    mats = materials_for(p)
    minx = bb.min.x.to_mm
    miny = bb.min.y.to_mm
    b = Builder.new(model.active_entities, p, mats)
    b.panel('Mặt đá', minx, miny - ov, bb.max.z.to_mm, bb.max.x.to_mm - minx,
            bb.max.y.to_mm - miny + ov, th, mats[:stone], 'top')
    model.commit_operation
  end

  # ---------------------------------------------------------------------------
  # Danh sách cắt ván
  # ---------------------------------------------------------------------------
  def self.collect_parts
    model = Sketchup.active_model
    roots = model.selection.empty? ? model.active_entities.to_a : model.selection.to_a
    rows = Hash.new(0)
    hardware = 0
    walk = lambda do |ents|
      ents.each do |e|
        if e.is_a?(Sketchup::Group)
          part = e.get_attribute(DICT, 'part')
          if part
            role = e.get_attribute(DICT, 'role')
            if role == 'hardware'
              hardware += 1
            else
              dims = e.get_attribute(DICT, 'dims') || [0, 0, 0]
              mat = e.material ? e.material.display_name : ''
              rows[[part, dims[0], dims[1], dims[2], mat]] += 1
            end
          else
            walk.call(e.entities)
          end
        elsif e.is_a?(Sketchup::ComponentInstance)
          walk.call(e.definition.entities)
        end
      end
    end
    walk.call(roots)
    [rows.sort_by { |k, _| [k[4], -k[3], k[0], -k[1]] }, hardware]
  end

  def self.fmt(n)
    n.to_f == n.to_i ? n.to_i.to_s : n.to_f.round(1).to_s
  end

  def self.cut_list
    rows, hardware = collect_parts
    if rows.empty?
      UI.messagebox('Không tìm thấy tấm ván nào của Kitchen Designer (trong vùng chọn hoặc toàn mô hình).')
      return
    end

    total_area = 0.0
    trs = rows.map.with_index(1) do |(k, qty), i|
      area = k[1] * k[2] * qty / 1_000_000.0
      total_area += area
      "<tr><td>#{i}</td><td>#{CGI.escapeHTML(k[0])}</td><td>#{fmt(k[1])}</td><td>#{fmt(k[2])}</td>" \
        "<td>#{fmt(k[3])}</td><td>#{qty}</td><td>#{format('%.3f', area)}</td>" \
        "<td>#{CGI.escapeHTML(k[4])}</td></tr>"
    end.join

    html = <<~HTML
      <!DOCTYPE html><html><head><meta charset="utf-8"><style>
      body{font-family:Segoe UI,Arial,sans-serif;font-size:13px;margin:12px;color:#222}
      table{border-collapse:collapse;width:100%}th,td{border:1px solid #ccc;padding:4px 6px;text-align:left}
      th{background:#f0ece4;position:sticky;top:0}tr:nth-child(even){background:#faf8f5}
      .bar{margin:10px 0;display:flex;gap:8px;align-items:center}
      button{padding:6px 14px;border:0;border-radius:4px;background:#7a5a40;color:#fff;cursor:pointer}
      </style></head><body>
      <h3 style="margin:0 0 6px">Danh sách cắt ván</h3>
      <div class="bar"><b>Tổng diện tích: #{format('%.2f', total_area)} m²</b>
      <span>· Tay nắm: #{hardware} cái</span><span style="flex:1"></span>
      <button onclick="sketchup.export()">Xuất CSV (Excel)</button></div>
      <table><tr><th>#</th><th>Chi tiết</th><th>Dài</th><th>Rộng</th><th>Dày</th><th>SL</th><th>m²</th><th>Vật liệu</th></tr>
      #{trs}</table></body></html>
    HTML

    dlg = UI::HtmlDialog.new(dialog_title: 'Danh sách cắt ván', preferences_key: 'KitchenDesigner.CutList',
                             width: 720, height: 560, style: UI::HtmlDialog::STYLE_DIALOG)
    dlg.set_html(html)
    dlg.add_action_callback('export') { |_ctx| export_csv(rows, hardware) }
    dlg.show
  end

  def self.export_csv(rows, hardware)
    path = UI.savepanel('Lưu danh sách cắt ván', '', 'danh_sach_cat_van.csv')
    return unless path
    path += '.csv' unless path.downcase.end_with?('.csv')
    q = ->(s) { '"' + s.to_s.gsub('"', '""') + '"' }
    lines = ['STT,Chi tiết,Dài (mm),Rộng (mm),Dày (mm),Số lượng,Diện tích (m2),Vật liệu']
    rows.each_with_index do |(k, qty), i|
      area = k[1] * k[2] * qty / 1_000_000.0
      lines << [i + 1, q.call(k[0]), fmt(k[1]), fmt(k[2]), fmt(k[3]), qty, format('%.3f', area), q.call(k[4])].join(',')
    end
    lines << ",#{q.call('Tay nắm')},,,,#{hardware},,"
    File.open(path, 'w:UTF-8') do |f|
      f.write("﻿")
      f.write(lines.join("\r\n"))
    end
    UI.messagebox("Đã lưu: #{path}")
  rescue StandardError => e
    UI.messagebox("Không lưu được file: #{e.message}")
  end

  # ---------------------------------------------------------------------------
  # Menu, toolbar, menu chuột phải
  # ---------------------------------------------------------------------------
  unless file_loaded?(__FILE__)
    icon = ->(n) { File.join(PLUGIN_DIR, 'icons', "#{n}.svg") }
    make = lambda do |text, tip, ico, &blk|
      cmd = UI::Command.new(text, &blk)
      cmd.tooltip = text
      cmd.status_bar_text = tip
      cmd.small_icon = icon.call(ico)
      cmd.large_icon = icon.call(ico)
      cmd
    end

    cmd_new  = make.call('Tạo tủ bếp...', 'Tạo tủ dưới, tủ trên, tủ cao, tủ ngăn kéo, tủ chậu hoặc cả dãy tủ', 'cabinet') { open_dialog }
    cmd_edit = make.call('Sửa tủ đang chọn...', 'Thay đổi thông số của tủ đang chọn', 'edit') { edit_selected }
    cmd_top  = make.call('Thêm mặt đá', 'Đặt mặt đá lên các tủ dưới đang chọn', 'countertop') { add_countertop }
    cmd_cut  = make.call('Danh sách cắt ván...', 'Thống kê các tấm ván và xuất CSV', 'cutlist') { cut_list }

    cmd_upd  = make.call('Kiểm tra cập nhật', "Kiểm tra và cài phiên bản mới (đang dùng #{VERSION})", 'update') { Updater.check }

    menu = UI.menu('Extensions').add_submenu('Kitchen Designer')
    menu.add_item(cmd_new)
    menu.add_item(cmd_edit)
    menu.add_separator
    menu.add_item(cmd_top)
    menu.add_item(cmd_cut)
    menu.add_separator
    menu.add_item(cmd_upd)
    menu.add_item('Cập nhật từ file .rbz...') { Updater.install_from_file }
    menu.add_item('Nguồn cập nhật...') { Updater.configure }
    menu.add_item("Giới thiệu (v#{VERSION})") do
      UI.messagebox("Kitchen Designer v#{VERSION}\nPlugin vẽ tủ bếp cho SketchUp.")
    end

    tb = UI::Toolbar.new('Kitchen Designer')
    [cmd_new, cmd_edit, cmd_top, cmd_cut].each { |c| tb.add_item(c) }
    tb.add_separator
    tb.add_item(cmd_upd)
    tb.get_last_state == TB_NEVER_SHOWN ? tb.show : tb.restore

    UI.add_context_menu_handler do |ctx|
      ctx.add_item(cmd_edit) if selected_cabinet
    end

    Updater.auto_check

    file_loaded(__FILE__)
  end
end
