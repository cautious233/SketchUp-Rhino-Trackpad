require 'sketchup.rb'

module Bobonie
  module Trackpad
    extend self

    def focus(model, view, x, y)
      ray = view.pickray(x, y)
      hit = model.raytest(ray)
      return hit.first if hit
      cam = view.camera
      plane = model.bounds.valid? ? model.bounds.center : cam.target
      if (plane - cam.eye).dot(cam.direction) <= 0.01
        plane = cam.target
      end
      Geom.intersect_line_plane(ray, [plane, cam.direction]) || cam.target
    end

    def pan(view, cam, x, y, dx, dy)
      plane = [@anchor, cam.direction]
      a = Geom.intersect_line_plane(view.pickray(x, y), plane)
      b = Geom.intersect_line_plane(view.pickray(x + dx, y + dy), plane)
      return unless a && b
      shift = b.vector_to(a)
      cam.set(cam.eye + shift, cam.target + shift, cam.up)
      view.camera = cam
    end

    def orbit(view, cam, dx, dy)
      yaw = Geom::Transformation.rotation(@anchor, @pole_up || Z_AXIS, -dx * 0.006)
      right = cam.xaxis.transform(yaw)
      elevation = Math.asin(cam.direction.z.clamp(-1.0, 1.0))
      tilt = -dy * 0.006
      unless @pole_up
        tilt = tilt.clamp(-Math::PI / 2 - elevation + 0.001, Math::PI / 2 - elevation - 0.001)
      end
      turn = Geom::Transformation.rotation(@anchor, right, tilt) * yaw
      cam.set(cam.eye.transform(turn), cam.target.transform(turn), cam.up.transform(turn))
      view.camera = cam
    end

    def zoom(view, cam, x, y, delta)
      factor = Math.exp(-delta.clamp(-2.0, 2.0))
      if cam.perspective?
        return if cam.eye.distance(@anchor).to_f * factor < 0.01 && factor < 1
        scale = Geom::Transformation.scaling(@anchor, factor)
        cam.set(cam.eye.transform(scale), cam.target.transform(scale), cam.up)
        view.camera = cam
      else
        old_height = cam.height.to_f
        new_height = (old_height * factor).clamp(0.01, 1.0e12)
        # Shift the camera toward the cursor by the same fraction that the
        # orthographic frame shrinks. Commit height and position in one redraw.
        center = Geom.intersect_line_plane(view.pickray(view.vpwidth / 2, view.vpheight / 2), [@anchor, cam.direction])
        if center
          shift = Geom::Vector3d.linear_combination(1.0 - new_height / old_height, center.vector_to(@anchor), 0.0, X_AXIS)
          cam.set(cam.eye + shift, cam.target + shift, cam.up)
        end
        cam.height = new_height
        view.camera = cam
      end
    end

    def apply(model, sample)
      sequence, mode, nx, ny, dx, dy, width, height = sample
      view = model.active_view
      x = (nx * view.vpwidth).round
      y = (ny * view.vpheight).round
      key = [model, sequence]
      cam = view.camera
      if @key != key
        # At a pole, rotating about world Z would only roll the plan on screen.
        # Keep the starting screen-up axis for the full swipe.
        @pole_up = cam.direction.z.abs > 1.0 - 1.0e-8 ? cam.up : nil
        @anchor = focus(model, view, x, y)
        @key = key
      elsif @mode != mode
        @anchor = Geom.intersect_line_plane(view.pickray(x, y), [@anchor, cam.direction]) || @anchor
      end
      @mode = mode
      if mode == 2
        zoom(view, cam, x, y, dx)
      elsif mode == 1
        pan(view, cam, x, y, dx * view.vpwidth / width, dy * view.vpheight / height)
      else
        orbit(view, cam, dx, dy)
      end
      view.invalidate
    end

    def enable
      return if @timer
      raise 'AppKit 手势监听未启动' unless TrackpadNative.start
      @timer = UI.start_timer(1.0 / 60, true) do
        begin
          samples = TrackpadNative.take
          if samples && (model = Sketchup.active_model)
            samples.each { |sample| apply(model, sample) }
          end
        rescue StandardError => e
          warn("Rhino 触控板导航已暂停：#{e.full_message}")
          disable
        end
      end
    end

    def disable
      UI.stop_timer(@timer) if @timer
      @timer = @key = @anchor = nil
      TrackpadNative.stop
    end

    require File.join(__dir__, 'navigation_103.bundle')

    unless file_loaded?(__FILE__)
      menu = UI.menu('Extensions')
      item = menu.add_item('Rhino 触控板导航') do
        @timer ? disable : enable
        Sketchup.write_default('BobonieTrackpad', 'enabled', !!@timer)
      end
      menu.set_validation_proc(item) { @timer ? MF_CHECKED : MF_UNCHECKED }
      UI.start_timer(0.5, false) do
        enable if Sketchup.read_default('BobonieTrackpad', 'enabled', true)
      end
      file_loaded(__FILE__)
    end
  end
end
