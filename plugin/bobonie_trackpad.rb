require 'sketchup.rb'
require 'extensions.rb'

module Bobonie
  module Trackpad
    unless file_loaded?(__FILE__)
      extension = SketchupExtension.new('Rhino 风格触控板导航', 'bobonie_trackpad/main')
      extension.description = '双指环绕，Shift 平移，捏合缩放。适用于 Mac 建模视口。'
      extension.version = '1.0.3'
      extension.creator = 'Bobonie'
      Sketchup.register_extension(extension, true)
      file_loaded(__FILE__)
    end
  end
end
