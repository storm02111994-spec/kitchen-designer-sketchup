# encoding: UTF-8
# Kitchen Designer - Plugin vẽ tủ bếp cho SketchUp
require 'sketchup.rb'
require 'extensions.rb'
require_relative 'kitchen_designer/version'

module KitchenDesigner
  unless file_loaded?(__FILE__)
    ext = SketchupExtension.new('Kitchen Designer - Vẽ tủ bếp', 'kitchen_designer/main')
    ext.version     = VERSION
    ext.creator     = 'Kitchen Designer'
    ext.description = 'Vẽ nhanh tủ bếp dưới, tủ trên, tủ cao, tủ ngăn kéo, tủ chậu, ' \
                      'dãy tủ tự động, mặt đá và xuất danh sách cắt ván.'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end
