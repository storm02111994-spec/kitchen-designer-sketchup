# encoding: UTF-8
module KitchenDesigner
  DICT = 'KitchenDesigner'.freeze unless defined?(DICT)

  # Tất cả kích thước tính bằng mm
  DEFAULTS = {
    'type'              => 'base',
    'width'             => 600,
    'height'            => 820,
    'depth'             => 560,
    'thickness'         => 18,
    'door_thickness'    => 18,
    'kick_height'       => 100,
    'kick_recess'       => 50,
    'doors'             => 2,
    'shelves'           => 1,
    'gap'               => 3,
    'handles'           => true,
    'elevation'         => 1450,
    'tall_split'        => 1400,
    # Hậu
    'back_type'         => 'inset',   # inset = hậu âm, overlay = hậu phủ sau lưng, none = không hậu
    'back_thickness'    => 5,
    'back_inset'        => 0,         # hậu âm vào so với mép sau hông (mm)
    'back_groove'       => 0,         # độ sâu rãnh soi trên hông để lắp hậu (mm)
    # Ngăn kéo
    'drawers'           => 0,
    'drawer_height'     => 180,
    'drawer_sizes'      => '',        # chia cao từng mặt ngăn kéo từ trên xuống, ví dụ "150,200,300"
    'drawer_depth'      => 0,         # sâu hộc kéo (0 = tự động theo ray chẵn 50 mm)
    'drawer_box_height' => 0,         # cao thành hộc (0 = tự động)
    'drawer_side_thk'   => 15,
    'drawer_bottom_thk' => 5,
    'drawer_slide_gap'  => 13,        # khe lắp ray mỗi bên
    # Tủ góc
    'corner_shape'      => 'L',       # L hoặc diamond (quả trám)
    'corner_side'       => 'left',    # góc tường trái hoặc phải
    'corner_a'          => 900,       # cạnh dọc tường sau
    'corner_b'          => 900,       # cạnh dọc tường bên
    # Dãy tủ
    'run_length'        => 2400,
    'module_max'        => 900,
    'with_wall'         => true,
    'wall_height'       => 700,
    'wall_depth'        => 350,
    'countertop'        => true,
    'top_thickness'     => 20,
    'top_overhang'      => 20,
    # Màu
    'carcass_color'     => '#f2efe8',
    'door_color'        => '#7a5a40',
    'stone_color'       => '#3c3c3c'
  }.freeze

  TYPE_NAMES = {
    'base'        => 'Tủ dưới',
    'drawer'      => 'Tủ ngăn kéo',
    'sink'        => 'Tủ chậu rửa',
    'wall'        => 'Tủ trên',
    'tall'        => 'Tủ cao',
    'corner_base' => 'Tủ góc dưới',
    'corner_wall' => 'Tủ góc trên',
    'run'         => 'Dãy tủ'
  }.freeze

  # ---------------------------------------------------------------------------
  # Dựng hình một tủ. Hệ trục: X = chiều rộng (trái -> phải),
  # Y = chiều sâu (mặt trước ở y = 0, lưng ở y = depth), Z = chiều cao.
  # Cánh/mặt hộc kéo nằm phía trước, từ y = -door_thickness đến 0.
  #
  # Tủ góc (góc trái): tường sau ở y = depth, tường trái ở x = 0.
  # Cánh 1 chạy dọc tường sau dài corner_a, cánh 2 chạy dọc tường trái dài corner_b
  # (từ y = depth - corner_b đến y = depth). Góc phải là bản đối xứng.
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
      when 'wall'        then build_wall
      when 'tall'        then build_tall
      when 'sink'        then build_base(true)
      when 'corner_base' then build_corner(false)
      when 'corner_wall' then build_corner(true)
      else build_base(false)
      end
    end

    # ---------------- Hình học cơ bản ----------------

    # Khối lăng trụ: đa giác pts (mm, mặt bằng XY) đặt ở cao độ z, đùn lên h
    def prism(name, pts, z, h, mat = @m[:carcass], role = 'panel', dims = nil)
      return nil if h < 0.5 || pts.size < 3
      g = @ents.add_group
      face = g.entities.add_face(pts.map { |x, y| Geom::Point3d.new(x.mm, y.mm, z.mm) })
      face.reverse! if face.normal.z < 0
      face.pushpull(h.mm)
      g.name = name
      g.material = mat
      unless dims
        xs = pts.map(&:first)
        ys = pts.map(&:last)
        dims = [xs.max - xs.min, ys.max - ys.min, h]
      end
      g.set_attribute(DICT, 'part', name)
      g.set_attribute(DICT, 'role', role)
      g.set_attribute(DICT, 'dims', dims.map { |n| n.round(1) }.sort.reverse)
      g
    end

    # Tấm ván hình hộp chữ nhật
    def panel(name, x, y, z, w, d, h, mat = @m[:carcass], role = 'panel')
      return nil if w < 0.5 || d < 0.5 || h < 0.5
      prism(name, [[x, y], [x + w, y], [x + w, y + d], [x, y + d]], z, h, mat, role, [w, d, h])
    end

    # Dải chữ nhật dọc đoạn p1 -> p2, lệch theo pháp tuyến n trong khoảng [o1, o2]
    def strip(p1, p2, n, o1, o2)
      [[p1[0] + n[0] * o1, p1[1] + n[1] * o1], [p2[0] + n[0] * o1, p2[1] + n[1] * o1],
       [p2[0] + n[0] * o2, p2[1] + n[1] * o2], [p1[0] + n[0] * o2, p1[1] + n[1] * o2]]
    end

    def along(p, u, s)
      [p[0] + u[0] * s, p[1] + u[1] * s]
    end

    # ---------------- Hậu ----------------

    def back_type
      t = @p['back_type'].to_s
      %w[inset overlay none].include?(t) ? t : 'inset'
    end

    # Khoảng từ mép sau hông tới mặt trong của hậu (phần lọt lòng bị chiếm)
    def back_space
      case back_type
      when 'none'    then 0.0
      when 'overlay' then v('back_thickness')
      else v('back_inset') + v('back_thickness')
      end
    end

    # Hậu phủ: hông ngắn lại bằng độ dày hậu để tổng sâu không đổi
    def side_cut
      back_type == 'overlay' ? v('back_thickness') : 0.0
    end

    def back_panel(w, d, z0, z1)
      bt = v('back_thickness')
      t = v('thickness')
      case back_type
      when 'none' then nil
      when 'overlay' then panel('Hậu', 0, d - bt, z0, w, bt, z1 - z0)
      else
        g = v('back_groove')
        panel('Hậu', t - g, d - back_space, z0, w - 2 * t + 2 * g, bt, z1 - z0)
      end
    end

    # ---------------- Tủ dưới / tủ ngăn kéo / tủ chậu ----------------
    def build_base(sink)
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); k = v('kick_height'); r = v('kick_recess')
      dd = d - back_space
      sd = d - side_cut

      panel('Hông trái', 0, 0, 0, t, sd, h)
      panel('Hông phải', w - t, 0, 0, t, sd, h)
      panel('Đáy', t, 0, k, w - 2 * t, dd, t)
      panel('Giằng trước', t, 0, h - t, w - 2 * t, 100, t)
      panel('Giằng sau', t, dd - 100, h - t, w - 2 * t, 100, t)
      back_panel(w, d, k, h) unless sink
      panel('Chân tủ', t, r, 0, w - 2 * t, t, k) if k > 0

      heights = drawer_fronts(h - k)
      z = h
      heights.each do |dh|
        front('Mặt hộc kéo', 0, w, z - dh, z)
        drawer_box(t, w - t, z - dh, z, dd)
        handle_h(w / 2.0, z - dh / 2.0)
        z -= dh
      end
      door_top = z
      return if door_top - k < 60

      if heights.any?
        panel('Vách ngang', t, 0, door_top - t, w - 2 * t, dd, t)
        shelves(t, w - t, k + t, door_top - t, dd) unless sink
      else
        shelves(t, w - t, k + t, h - t, dd) unless sink
      end
      doors(0, w, k, door_top, @p['doors'].to_i, :top)
    end

    # Chiều cao các mặt ngăn kéo từ trên xuống
    def drawer_fronts(avail)
      custom = @p['drawer_sizes'].to_s.split(/[,;\s]+/).map(&:to_f).select { |x| x > 0 }
      n = custom.empty? ? @p['drawers'].to_i : custom.size
      return [] if n <= 0
      no_doors = @p['doors'].to_i == 0
      sizes = if custom.any? then custom
              elsif no_doors then Array.new(n, avail / n)
              else Array.new(n, v('drawer_height'))
              end
      if no_doors && n > 1
        rest = avail - sizes[0..-2].sum
        sizes[-1] = rest if rest > 40
      elsif no_doors
        sizes = [avail]
      end
      total = sizes.sum
      sizes = sizes.map { |x| x * avail / total } if total > avail
      sizes
    end

    # Hộc kéo: 2 hông, đầu, hậu, đáy
    def drawer_box(x0, x1, z0, z1, depth)
      sl = v('drawer_slide_gap')
      st = v('drawer_side_thk')
      bt = v('drawer_bottom_thk')
      fh = z1 - z0
      bw = x1 - x0 - 2 * sl
      bd = v('drawer_depth')
      bd = [((depth - 30) / 50).floor * 50, 250].max if bd <= 0
      bd = [bd, depth - 15].min
      bh = v('drawer_box_height')
      bh = fh - 60 if bh <= 0
      bh = [[bh, fh - 20].min, 40].max
      bx = x0 + sl
      by = 10
      bz = z0 + [[25.0, fh - bh - 5].min, 0].max
      panel('Hông hộc kéo', bx, by, bz, st, bd, bh)
      panel('Hông hộc kéo', bx + bw - st, by, bz, st, bd, bh)
      panel('Đầu hộc kéo', bx + st, by, bz, bw - 2 * st, st, bh)
      panel('Hậu hộc kéo', bx + st, by + bd - st, bz, bw - 2 * st, st, bh)
      panel('Đáy hộc kéo', bx + st, by + st, bz, bw - 2 * st, bd - 2 * st, bt)
    end

    # ---------------- Tủ trên (treo tường) ----------------
    def build_wall
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); e = v('elevation')
      dd = d - back_space
      sd = d - side_cut

      panel('Hông trái', 0, 0, e, t, sd, h)
      panel('Hông phải', w - t, 0, e, t, sd, h)
      panel('Nóc', t, 0, e + h - t, w - 2 * t, dd, t)
      panel('Đáy', t, 0, e, w - 2 * t, dd, t)
      back_panel(w, d, e, e + h)
      shelves(t, w - t, e + t, e + h - t, dd)
      doors(0, w, e, e + h, @p['doors'].to_i, :bottom)
    end

    # ---------------- Tủ cao ----------------
    def build_tall
      w = v('width'); h = v('height'); d = v('depth')
      t = v('thickness'); k = v('kick_height'); r = v('kick_recess')
      dd = d - back_space
      sd = d - side_cut
      split = v('tall_split')
      split = h * 0.6 if split < k + 300 || split > h - 300

      panel('Hông trái', 0, 0, 0, t, sd, h)
      panel('Hông phải', w - t, 0, 0, t, sd, h)
      panel('Đáy', t, 0, k, w - 2 * t, dd, t)
      panel('Nóc', t, 0, h - t, w - 2 * t, dd, t)
      back_panel(w, d, k, h)
      panel('Chân tủ', t, r, 0, w - 2 * t, t, k) if k > 0
      panel('Vách ngang', t, 0, split - t, w - 2 * t, dd, t)

      shelves(t, w - t, k + t, split - t, dd)
      shelves(t, w - t, split, h - t, dd)
      n = @p['doors'].to_i
      doors(0, w, k, split, n, :top)
      doors(0, w, split, h, n, :bottom)
    end

    # ---------------- Tủ góc chữ L / quả trám ----------------
    def build_corner(wall)
      a = v('corner_a'); b = v('corner_b'); d = v('depth'); h = v('height')
      t = v('thickness'); dt = v('door_thickness'); g = v('gap')
      k = wall ? 0.0 : v('kick_height')
      r = v('kick_recess')
      e = wall ? v('elevation') : 0.0
      diamond = @p['corner_shape'] == 'diamond'
      suffix = diamond ? ' (quả trám)' : ' (chữ L)'
      ye = d - b                     # mép đầu cánh dọc tường bên
      bs = back_space
      sc = side_cut
      z0 = e + k
      z1 = e + h
      pos = wall ? :bottom : :top

      # Đường chéo mặt trước (quả trám): từ đầu cánh 1 (a, 0) tới đầu cánh 2 (d, ye)
      p1 = [a, 0.0]
      p2 = [d, ye]
      dx = p2[0] - p1[0]; dy = p2[1] - p1[1]
      len = Math.hypot(dx, dy)
      u = [dx / len, dy / len]
      n_out = [-u[1], u[0]]
      n_out = [u[1], -u[0]] if n_out[0] * (p1[0] - 0) + n_out[1] * (p1[1] - d) < 0

      # Đa giác lọt lòng, thụt vào s mm so với mặt trước
      inner = lambda do |s|
        if diamond
          q = [p1[0] - n_out[0] * s, p1[1] - n_out[1] * s]
          x_r = a - t
          y_r = q[1] + u[1] * (x_r - q[0]) / u[0]
          y_l = ye + t
          x_l = q[0] + u[0] * (y_l - q[1]) / u[1]
          [[bs, d - bs], [x_r, d - bs], [x_r, y_r], [x_l, y_l], [bs, y_l]]
        else
          [[bs, d - bs], [a - t, d - bs], [a - t, s], [d - s, s], [d - s, ye + t], [bs, ye + t]]
        end
      end

      # Thân
      panel('Hông', a - t, 0, e, t, d - sc, h)
      panel('Hông', sc, ye, e, d - sc, t, h)
      corner_backs(a, d, ye, z0, z1)
      prism('Đáy' + suffix, inner.call(0), z0, t)
      prism('Nóc' + suffix, inner.call(0), z1 - t, t)

      # Đợt
      ns = @p['shelves'].to_i
      if ns > 0
        space = (z1 - z0 - 2 * t - ns * t) / (ns + 1)
        if space >= 60
          ns.times do |i|
            prism('Đợt' + suffix, inner.call(20), z0 + t + space * (i + 1) + t * i, t)
          end
        end
      end

      # Chân tủ
      if k > 0
        if diamond
          pts = inner.call(r)
          prism('Chân tủ', strip(pts[2], pts[3], n_out, -t, 0), 0, k)
        else
          panel('Chân tủ', d - r, r, 0, a - t - (d - r), t, k)
          panel('Chân tủ', d - r - t, ye + t, 0, t, r - ye, k)
        end
      end

      # Cánh
      nd = @p['doors'].to_i
      if nd > 0
        fh = z1 - z0 - g
        if diamond
          parts = nd >= 2 ? 2 : 1
          # cắt bớt 2 đầu để mặt ngoài cánh không lòi ra khỏi hông tủ
          trim1 = [-n_out[0] * dt / u[0], 0].max
          trim2 = [n_out[1] * dt / u[1], 0].max
          seg = (len - trim1 - trim2) / parts
          parts.times do |i|
            s0 = trim1 + seg * i + g / 2
            s1 = trim1 + seg * (i + 1) - g / 2
            prism('Cánh', strip(along(p1, u, s0), along(p1, u, s1), n_out, 0, dt), z0 + g / 2, fh,
                  @m[:door], 'panel', [s1 - s0, fh, dt])
            # tay nắm: cánh đơn ở đầu xa, cánh đôi ở giữa
            hs = parts == 1 ? s1 - 40 : (i.zero? ? s1 - 40 : s0 + 40)
            hz = handle_z(z0, z1, pos)
            if hz && @p['handles']
              prism('Tay nắm', strip(along(p1, u, hs - 6), along(p1, u, hs + 6), n_out, dt, dt + 25),
                    hz[0], hz[1], @m[:handle], 'hardware')
            end
          end
        else
          # Cánh xếp: cánh 1 trên mặt y = 0, cánh 2 trên mặt x = d (che góc trong)
          panel('Cánh', d + dt + g / 2, -dt, z0 + g / 2, a - d - dt - g, dt, fh, @m[:door])
          panel('Cánh', d, ye + g / 2, z0 + g / 2, dt, -dt - ye - g, fh, @m[:door])
          hz = handle_z(z0, z1, pos)
          if hz && @p['handles']
            panel('Tay nắm', a - 46, -dt - 25, hz[0], 12, 25, hz[1], @m[:handle], 'hardware')
            panel('Tay nắm', d + dt, ye + 34, hz[0], 25, 12, hz[1], @m[:handle], 'hardware')
          end
        end
      end

      mirror_x(a) if @p['corner_side'] == 'right'
    end

    def corner_backs(a, d, ye, z0, z1)
      bt = v('back_thickness')
      t = v('thickness')
      case back_type
      when 'none' then nil
      when 'overlay'
        panel('Hậu', 0, d - bt, z0, a, bt, z1 - z0)
        panel('Hậu', 0, ye, z0, bt, d - bt - ye, z1 - z0)
      else
        g = v('back_groove')
        bs = back_space
        x0 = bs - bt
        panel('Hậu', x0, d - bs, z0, a - t + g - x0, bt, z1 - z0)
        panel('Hậu', x0, ye + t - g, z0, bt, (d - bs) - (ye + t - g), z1 - z0)
      end
    end

    def mirror_x(a)
      tr = Geom::Transformation.translation([a.mm, 0, 0]) * Geom::Transformation.scaling(ORIGIN, -1, 1, 1)
      @ents.transform_entities(tr, @ents.to_a)
    end

    # ---------------- Chi tiết dùng chung ----------------
    def shelves(x0, x1, z0, z1, depth, n = @p['shelves'].to_i)
      return if n <= 0
      t = v('thickness')
      space = (z1 - z0 - n * t) / (n + 1)
      return if space < 60
      n.times do |i|
        z = z0 + space * (i + 1) + t * i
        panel('Đợt', x0, 20, z, x1 - x0, depth - 20, t)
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

    # [z, chiều dài] của tay nắm dọc, nil nếu cánh quá thấp
    def handle_z(z0, z1, pos)
      len = [128.0, z1 - z0 - 80].min
      return nil if len < 40
      z = pos == :top ? z1 - 60 - len : z0 + 60
      [[[z, z0 + 20].max, z1 - 20 - len].min, len]
    end

    def handle_v(x, z0, z1, pos)
      return unless @p['handles']
      hz = handle_z(z0, z1, pos)
      return unless hz
      panel('Tay nắm', x - 6, -v('door_thickness') - 25, hz[0], 12, 25, hz[1], @m[:handle], 'hardware')
    end

    def handle_h(xc, zc)
      return unless @p['handles']
      panel('Tay nắm', xc - 64, -v('door_thickness') - 25, zc - 6, 128, 25, 12, @m[:handle], 'hardware')
    end
  end
end
