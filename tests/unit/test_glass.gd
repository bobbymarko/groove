extends TestCase
## Glass is one pane deep (Design.md, Glass; R46): GlassPanel.


func test_a_panel_on_a_pane_is_an_item() -> void:
	var host := Control.new()
	var pane := GlassPanel.new()
	host.add_child(pane)
	var box := VBoxContainer.new()
	pane.add_child(box)
	var row := GlassPanel.new()
	box.add_child(row)
	var deeper := GlassPanel.new()
	row.add_child(deeper)
	assert_false(GlassPanel.on_pane(pane))
	assert_true(GlassPanel.on_pane(row))
	assert_true(GlassPanel.on_pane(deeper))
	host.free()


func test_a_picked_item_is_cyan() -> void:
	var row := GlassPanel.new()
	row._nested = true
	HudStyle.mark_item(row, true)
	assert_eq((row.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, HudStyle.GLASS_ITEM_PICKED)
	HudStyle.mark_item(row, false)
	assert_eq((row.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, HudStyle.GLASS_ITEM)
	row.free()
