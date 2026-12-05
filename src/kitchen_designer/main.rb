# encoding: UTF-8
require 'sketchup.rb'
require 'json'
require 'cgi'
require_relative 'version'
require_relative 'updater'

module KitchenDesigner
  PLUGIN_DIR = File.dirname(__FILE__).freeze
  DICT = 'KitchenDesigner'.freeze

  # Tất cả kích thước tính bằng mm
  DEFAULTS = {
    'type'           => 'base',
    'width'          => 600,
    'height'         => 820,
    'depth'          => 560,
    'thickness'      => 18,
    'back_thickness' => 5,
    'door_thickness' => 18,
    'kick_height'    => 100,
    'kick_recess'    => 50,
    'doors'          => 2,
    'drawers'        => 0,
    'drawer_height'  => 180,
    'shelves'        => 1,
    'gap'            => 3,
    'handles'        => true,
    'elevation'      => 1450,
    'tall_split'     => 1400,
    'run_length'     => 2400,
    'module_max'     => 900,
    'with_wall'      => true,
    'wall_height'    => 700,
    'wall_depth'     => 350,
    'countertop'     => true,
    'top_thickness'  => 20,
    'top_overhang'   => 20,
    'carcass_color'  => '#f2efe8',
    'door_color'     => '#7a5a40',
    'stone_color'    => '#3c3c3c'
  }.freeze

  TYPE_NAMES = {
    'base'   => 'Tủ dưới',
    'drawer' => 'Tủ ngăn kéo',
    'sink'   => 'Tủ chậu rửa',
    'wall'   => 'Tủ trên',
    'tall'   => 'Tủ cao',
    'run'    => 'Dãy tủ'
  }.freeze

  # ---------------------------------------------------------------------------
  # Dựng hình một tủ. Hệ trục: X = chiều rộng (trái -> phải),
  # Y = chiều sâu (mặt trước ở y = 0, lưng ở y = depth), Z = chiều cao.
  # Cánh/mặt hộc kéo nằm phía trước, từ y = -door_thickness đến 0.
  # ---------------------------------------------------------------------------
  class Builder
    def initialize(entities, params, mats)
      @ents = entities
      @p = params
      @m = mats
    end

    def v(key)
      @p[key].to_f
    end

    def build
      case @p['type']
      when 'wall' then build_wall
      when 'tall' then build_tall
      when 'sink' then build_base(true)
      else build_base(false)
      end
    end

    # Tạo một tấm ván dạng hộp (group) và gắn thông tin để xuất danh sách cắt
    def panel(name, x, y, z, w, d, h, mat, role = 'panel')
      return nil if w < 0.5 || d < 0.5 || h < 0.5
      g = @ents.add_group
      pts = [[x, y, z], [x + w, y, z], [x + w, y + d, z], [x, y + d, z]].map do |a|
        Geom::Point3d.new(a[0].mm, a[1].mm, a[2].mm)
      end
      face = g.entities.add_face(pts)
      face.reverse! if face.normal.z < 0
      face.pushpull(h.mm)
      g.name = name
      g.material = mat
      dims = [w, d, h].map { |n| n.round(1) }.sort.reverse
      g.set_attribute(DICT, 'part', name)
      g.set_attribute(DICT, 'role', role)
      g.set_attribute(DICT, 'dims', dims)
      g
    end

    # ---------------- Tủ dưới / tủ ngăn kéo / tủ chậu ----------------
    def build_base(sink)
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); bt = v('back_thickness')
      k = v('kick_height'); r = v('kick_recess')
      c = @m[:carcass]

      panel('Hông trái', 0, 0, 0, t, d, h, c)
      panel('Hông phải', w - t, 0, 0, t, d, h, c)
      panel('Đáy', t, 0, k, w - 2 * t, d - bt, t, c)
      panel('Giằng trước', t, 0, h - t, w - 2 * t, 100, t, c)
      panel('Giằng sau', t, d - bt - 100, h - t, w - 2 * t, 100, t, c)
      panel('Hậu', t, d - bt, k, w - 2 * t, bt, h - k, c) unless sink
      panel('Chân tủ', t, r, 0, w - 2 * t, t, k, c) if k > 0

      n_dr = @p['drawers'].to_i
      n_door = @p['doors'].to_i
      dh = v('drawer_height')
      dh = (h - k) / n_dr if n_dr > 0 && n_door == 0
      door_top = h - n_dr * dh

      # Ngăn kéo xếp từ trên xuống
      z = h
      n_dr.times do
        z1 = z
        z0 = z - dh
        front('Mặt hộc kéo', 0, w, z0, z1)
        drawer_box(t, w - t, z0, z1, d - bt)
        handle_h(w / 2.0, (z0 + z1) / 2.0)
        z = z0
      end

      return if n_door == 0 && n_dr > 0

      if n_dr > 0
        panel('Vách ngang', t, 0, door_top - t, w - 2 * t, d - bt, t, c)
        shelves(t, w - t, k + t, door_top - t, d - bt) unless sink
      else
        shelves(t, w - t, k + t, h - t, d - bt) unless sink
      end
      doors(0, w, k, door_top, n_door, :top)
    end

    # ---------------- Tủ trên (treo tường) ----------------
    def build_wall
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); bt = v('back_thickness')
      e = v('elevation')
      c = @m[:carcass]

      panel('Hông trái', 0, 0, e, t, d, h, c)
      panel('Hông phải', w - t, 0, e, t, d, h, c)
      panel('Nóc', t, 0, e + h - t, w - 2 * t, d - bt, t, c)
      panel('Đáy', t, 0, e, w - 2 * t, d - bt, t, c)
      panel('Hậu', t, d - bt, e, w - 2 * t, bt, h, c)
      shelves(t, w - t, e + t, e + h - t, d - bt)
      doors(0, w, e, e + h, @p['doors'].to_i, :bottom)
    end

    # ---------------- Tủ cao (tủ lạnh, tủ đồ khô) ----------------
    def build_tall
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); bt = v('back_thickness')
      k = v('kick_height'); r = v('kick_recess')
      c = @m[:carcass]
      split = v('tall_split')
      split = h * 0.6 if split < k + 300 || split > h - 300

      panel('Hông trái', 0, 0, 0, t, d, h, c)
      panel('Hông phải', w - t, 0, 0, t, d, h, c)
      panel('Đáy', t, 0, k, w - 2 * t, d - bt, t, c)
      panel('Nóc', t, 0, h - t, w - 2 * t, d - bt, t, c)
      panel('Hậu', t, d - bt, k, w - 2 * t, bt, h - k, c)
      panel('Chân tủ', t, r, 0, w - 2 * t, t, k, c) if k > 0
      panel('Vách ngang', t, 0, split - t, w - 2 * t, d - bt, t, c)

      shelves(t, w - t, k + t, split - t, d - bt)
      shelves(t, w - t, split, h - t, d - bt)
      n = @p['doors'].to_i
      doors(0, w, k, split, n, :top)
      doors(0, w, split, h, n, :bottom)
    end

    # ---------------- Chi tiết dùng chung ----------------
    def shelves(x0, x1, z0, z1, depth, n = @p['shelves'].to_i)
      return if n <= 0
      t = v('thickness')
      space = (z1 - z0 - n * t) / (n + 1)
      return if space < 60
      n.times do |i|
        z = z0 + space * (i + 1) + t * i
        panel('Đợt', x0, 20, z, x1 - x0, depth - 20, t, @m[:carcass])
      end
    end

    def front(name, x0, x1, z0, z1)
      g = v('gap'); dt = v('door_thickness')
      panel(name, x0 + g / 2, -dt, z0 + g / 2, x1 - x0 - g, dt, z1 - z0 - g, @m[:door])
    end

    def doors(x0, x1, z0, z1, n, handle_pos)
      return if n <= 0
      if n == 1
        front('Cánh', x0, x1, z0, z1)
        handle_v(x1 - 40, z0, z1, handle_pos)
      else
        mid = (x0 + x1) / 2.0
        front('Cánh', x0, mid, z0, z1)
        front('Cánh', mid, x1, z0, z1)
        handle_v(mid - 40, z0, z1, handle_pos)
        handle_v(mid + 40, z0, z1, handle_pos)
      end
    end

    def handle_v(x, z0, z1, pos)
      return unless @p['handles']
      len = [128.0, z1 - z0 - 80].min
      return if len < 40
      z = pos == :top ? z1 - 60 - len : z0 + 60
      z = [[z, z0 + 20].max, z1 - 20 - len].min
      panel('Tay nắm', x - 6, -v('door_thickness') - 25, z, 12, 25, len, @m[:handle], 'hardware')
    end

    def handle_h(xc, zc)
      return unless @p['handles']
      panel('Tay nắm', xc - 64, -v('door_thickness') - 25, zc - 6, 128, 25, 12, @m[:handle], 'hardware')
    end

    # Hộc kéo đơn giản: 2 hông, đầu, hậu, đáy (ray 13 mm mỗi bên)
    def drawer_box(x0, x1, z0, z1, depth)
      c = @m[:carcass]
      bw = x1 - x0 - 26
      bd = [((depth - 30) / 50).floor * 50, 250].max
      bh = [z1 - z0 - 60, 60].max
      bx = x0 + 13
      by = 10
      bz = z0 + 25
      tt = 15
      panel('Hông hộc kéo', bx, by, bz, tt, bd, bh, c)
      panel('Hông hộc kéo', bx + bw - tt, by, bz, tt, bd, bh, c)
      panel('Đầu hộc kéo', bx + tt, by, bz, bw - 2 * tt, tt, bh, c)
      panel('Hậu hộc kéo', bx + tt, by + bd - tt, bz, bw - 2 * tt, tt, bh, c)
      panel('Đáy hộc kéo', bx + tt, by + tt, bz, bw - 2 * tt, bd - 2 * tt, 5, c)
    end
  end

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
    if p['type'] == 'run'
      return 'Chiều dài dãy tủ phải >= 300 mm.' if p['run_length'].to_f < 300
    elsif p['width'].to_f < 2 * t + 50
      return 'Chiều rộng quá nhỏ so với độ dày ván.'
    end
    return 'Chiều cao quá nhỏ.' if p['height'].to_f < 150
    return 'Chiều sâu quá nhỏ.' if p['depth'].to_f < 100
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
