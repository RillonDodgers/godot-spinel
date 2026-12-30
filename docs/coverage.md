# Alpha.2 binding coverage

Godot 4.8 stable declares **268 core node classes** including Node. The SDK exposes all of them as script bases. Of these, 243 permit native construction and 25 are abstract.

| Declared on runtime nodes | Available | Total |
| --- | ---: | ---: |
| Callable methods | 6,096 | 6,096 |
| Properties | 2,119 | 2,119 |
| Signals | 295 | 295 |
| Virtual callbacks | See below | 70 |

The generator emits 6,092 native method entries. Ruby handles `get_node`, `get_node_or_null`, `set_process` and `queue_free` directly. Counts include accessors and count inherited members once at their declaring class. Object, Resource, singleton and other dependency members are outside these node totals.

## What the tests establish

The inventory compares every declared node member with the SDK index and public RBS. A separate walk of the API produces explicit Ruby assertions for construction, inheritance, identity and abstract rejection. Each generated class reports a result. The headless run exercises 242 concrete classes and 25 abstract classes. It skips construction of `OpenXRRenderModelManager` when the OpenXR extension is inactive because Godot requires it for native notifications.

The [runtime scene](../tests/fixtures/runtime_probe.rb) exercises a smaller set of actual calls. Alpha.3 will test behavior more broadly. Editor-only classes and native pointer signatures are excluded. Node scripts receive `_ready`, `_process` and `_physics_process`. Other virtual callbacks need their own engine-to-Ruby dispatch.

## Per-class declaration counts

Run `mise run coverage` for the local report from `build/extension_api.json`. The method denominator below includes virtual callbacks, which Godot invokes on a script. The numerator counts callable bindings.

| Class | Methods | Properties | Signals |
| --- | ---: | ---: | ---: |
| AcceptDialog | 16/16 | 5/5 | 3/3 |
| AimModifier3D | 10/10 | 1/1 | 0/0 |
| AnimatableBody2D | 2/2 | 1/1 | 0/0 |
| AnimatableBody3D | 2/2 | 1/1 | 0/0 |
| AnimatedSprite2D | 27/27 | 10/10 | 5/5 |
| AnimatedSprite3D | 19/19 | 6/6 | 5/5 |
| AnimationMixer | 40/41 | 10/10 | 7/7 |
| AnimationPlayer | 56/56 | 13/13 | 2/2 |
| AnimationTree | 8/8 | 3/3 | 1/1 |
| Area2D | 36/36 | 15/15 | 8/8 |
| Area3D | 50/50 | 22/22 | 8/8 |
| AreaLight3D | 6/6 | 5/5 | 0/0 |
| AspectRatioContainer | 8/8 | 4/4 | 0/0 |
| AudioListener2D | 3/3 | 0/0 | 0/0 |
| AudioListener3D | 6/6 | 1/1 | 0/0 |
| AudioStreamPlayer | 28/28 | 11/11 | 1/1 |
| AudioStreamPlayer2D | 34/34 | 14/14 | 1/1 |
| AudioStreamPlayer3D | 50/50 | 22/22 | 1/1 |
| BackBufferCopy | 4/4 | 2/2 | 0/0 |
| BaseButton | 24/26 | 10/10 | 4/4 |
| Bone2D | 11/11 | 1/1 | 0/0 |
| BoneAttachment3D | 12/12 | 5/5 | 0/0 |
| BoneConstraint3D | 17/17 | 0/0 | 0/0 |
| BoneSpaceAdjuster3D | 13/13 | 2/2 | 0/0 |
| BoneTwistDisperser3D | 34/34 | 2/2 | 0/0 |
| BoxContainer | 7/7 | 3/3 | 0/0 |
| Button | 26/26 | 13/13 | 0/0 |
| CCDIK3D | 0/0 | 0/0 | 0/0 |
| CPUParticles2D | 77/77 | 69/69 | 1/1 |
| CPUParticles3D | 90/90 | 77/77 | 1/1 |
| CSGBox3D | 4/4 | 2/2 | 0/0 |
| CSGCombiner3D | 0/0 | 0/0 | 0/0 |
| CSGCylinder3D | 12/12 | 6/6 | 0/0 |
| CSGMesh3D | 4/4 | 2/2 | 0/0 |
| CSGPolygon3D | 34/34 | 17/17 | 0/0 |
| CSGPrimitive3D | 2/2 | 1/1 | 0/0 |
| CSGShape3D | 26/26 | 9/9 | 0/0 |
| CSGSphere3D | 10/10 | 5/5 | 0/0 |
| CSGTorus3D | 12/12 | 6/6 | 0/0 |
| Camera2D | 52/52 | 28/28 | 0/0 |
| Camera3D | 49/49 | 15/15 | 0/0 |
| CanvasGroup | 6/6 | 3/3 | 0/0 |
| CanvasItem | 93/94 | 16/16 | 4/4 |
| CanvasLayer | 22/22 | 9/9 | 1/1 |
| CanvasModulate | 2/2 | 1/1 | 0/0 |
| CenterContainer | 2/2 | 1/1 | 0/0 |
| ChainIK3D | 17/17 | 0/0 | 0/0 |
| CharacterBody2D | 48/48 | 15/15 | 0/0 |
| CharacterBody3D | 49/49 | 15/15 | 0/0 |
| CheckBox | 0/0 | 0/0 | 0/0 |
| CheckButton | 0/0 | 0/0 | 0/0 |
| CodeEdit | 114/117 | 22/22 | 5/5 |
| CollisionObject2D | 36/41 | 5/5 | 5/5 |
| CollisionObject3D | 32/35 | 6/6 | 3/3 |
| CollisionPolygon2D | 12/12 | 6/6 | 0/0 |
| CollisionPolygon3D | 12/12 | 6/6 | 0/0 |
| CollisionShape2D | 12/12 | 6/6 | 0/0 |
| CollisionShape3D | 10/10 | 4/4 | 0/0 |
| ColorPicker | 30/30 | 12/12 | 3/3 |
| ColorPickerButton | 8/8 | 3/3 | 3/3 |
| ColorRect | 2/2 | 1/1 | 0/0 |
| ConeTwistJoint3D | 2/2 | 5/5 | 0/0 |
| ConfirmationDialog | 3/3 | 1/1 | 0/0 |
| Container | 4/6 | 1/1 | 2/2 |
| Control | 187/201 | 63/63 | 10/10 |
| ConvertTransformModifier3D | 22/22 | 1/1 | 0/0 |
| CopyTransformModifier3D | 30/30 | 1/1 | 0/0 |
| DampedSpringJoint2D | 8/8 | 4/4 | 0/0 |
| Decal | 24/24 | 15/15 | 0/0 |
| DirectionalLight2D | 2/2 | 2/2 | 0/0 |
| DirectionalLight3D | 6/6 | 9/9 | 0/0 |
| FABRIK3D | 0/0 | 0/0 | 0/0 |
| FileDialog | 50/50 | 25/25 | 4/4 |
| FlowContainer | 9/9 | 4/4 | 0/0 |
| FogVolume | 6/6 | 3/3 | 0/0 |
| FoldableContainer | 22/22 | 8/8 | 1/1 |
| GPUParticles2D | 57/57 | 26/26 | 1/1 |
| GPUParticles3D | 63/63 | 32/32 | 1/1 |
| GPUParticlesAttractor3D | 8/8 | 4/4 | 0/0 |
| GPUParticlesAttractorBox3D | 2/2 | 1/1 | 0/0 |
| GPUParticlesAttractorSphere3D | 2/2 | 1/1 | 0/0 |
| GPUParticlesAttractorVectorField3D | 4/4 | 2/2 | 0/0 |
| GPUParticlesCollision3D | 2/2 | 1/1 | 0/0 |
| GPUParticlesCollisionBox3D | 2/2 | 1/1 | 0/0 |
| GPUParticlesCollisionHeightField3D | 12/12 | 5/5 | 0/0 |
| GPUParticlesCollisionSDF3D | 12/12 | 5/5 | 0/0 |
| GPUParticlesCollisionSphere3D | 2/2 | 1/1 | 0/0 |
| Generic6DOFJoint3D | 16/16 | 0/0 | 0/0 |
| GeometryInstance3D | 34/34 | 16/16 | 0/0 |
| GraphEdit | 75/79 | 25/25 | 19/19 |
| GraphElement | 12/12 | 6/6 | 8/8 |
| GraphFrame | 13/13 | 6/6 | 1/1 |
| GraphNode | 42/43 | 3/3 | 2/2 |
| GridContainer | 2/2 | 1/1 | 0/0 |
| GridMap | 60/60 | 15/15 | 2/2 |
| GrooveJoint2D | 4/4 | 2/2 | 0/0 |
| HBoxContainer | 0/0 | 0/0 | 0/0 |
| HFlowContainer | 0/0 | 0/0 | 0/0 |
| HScrollBar | 0/0 | 0/0 | 0/0 |
| HSeparator | 0/0 | 0/0 | 0/0 |
| HSlider | 0/0 | 0/0 | 0/0 |
| HSplitContainer | 0/0 | 0/0 | 0/0 |
| HTTPRequest | 27/27 | 9/9 | 1/1 |
| HingeJoint3D | 4/4 | 0/0 | 0/0 |
| IKModifier3D | 6/6 | 1/1 | 0/0 |
| ImporterMeshInstance3D | 20/20 | 10/10 | 0/0 |
| InstancePlaceholder | 3/3 | 0/0 | 0/0 |
| ItemList | 85/85 | 18/18 | 5/5 |
| IterateIK3D | 24/24 | 5/5 | 0/0 |
| JacobianIK3D | 0/0 | 0/0 | 0/0 |
| Joint2D | 9/9 | 4/4 | 0/0 |
| Joint3D | 9/9 | 4/4 | 0/0 |
| Label | 56/56 | 25/25 | 0/0 |
| Label3D | 61/61 | 33/33 | 0/0 |
| Light2D | 32/32 | 15/15 | 0/0 |
| Light3D | 33/33 | 29/29 | 0/0 |
| LightOccluder2D | 6/6 | 3/3 | 0/0 |
| LightmapGI | 46/46 | 23/23 | 0/0 |
| LightmapProbe | 0/0 | 0/0 | 0/0 |
| LimitAngularVelocityModifier3D | 16/16 | 4/4 | 0/0 |
| Line2D | 34/34 | 14/14 | 0/0 |
| LineBase3D | 0/0 | 0/0 | 0/0 |
| LineEdit | 97/97 | 36/36 | 4/4 |
| LinkButton | 18/18 | 9/9 | 0/0 |
| LookAtModifier3D | 65/65 | 31/31 | 0/0 |
| MarginContainer | 0/0 | 0/0 | 0/0 |
| Marker2D | 2/2 | 1/1 | 0/0 |
| Marker3D | 2/2 | 1/1 | 0/0 |
| MenuBar | 24/24 | 6/6 | 0/0 |
| MenuButton | 7/7 | 2/2 | 1/1 |
| MeshInstance2D | 4/4 | 2/2 | 1/1 |
| MeshInstance3D | 21/21 | 3/3 | 0/0 |
| MissingNode | 8/8 | 4/4 | 0/0 |
| ModifierBoneTarget3D | 4/4 | 2/2 | 0/0 |
| MultiMeshInstance2D | 4/4 | 2/2 | 1/1 |
| MultiMeshInstance3D | 2/2 | 1/1 | 0/0 |
| MultiplayerSpawner | 11/11 | 3/3 | 2/2 |
| MultiplayerSynchronizer | 17/17 | 6/6 | 3/3 |
| NavigationAgent2D | 80/80 | 30/30 | 6/6 |
| NavigationAgent3D | 86/86 | 33/33 | 6/6 |
| NavigationLink2D | 23/23 | 7/7 | 0/0 |
| NavigationLink3D | 23/23 | 7/7 | 0/0 |
| NavigationObstacle2D | 19/19 | 7/7 | 0/0 |
| NavigationObstacle3D | 23/23 | 9/9 | 0/0 |
| NavigationRegion2D | 21/21 | 6/6 | 2/2 |
| NavigationRegion3D | 21/21 | 6/6 | 2/2 |
| NinePatchRect | 12/12 | 9/9 | 1/1 |
| Node | 121/133 | 14/14 | 11/11 |
| Node2D | 33/33 | 12/12 | 0/0 |
| Node3D | 71/71 | 17/17 | 1/1 |
| OccluderInstance3D | 8/8 | 3/3 | 0/0 |
| OmniLight3D | 2/2 | 3/3 | 0/0 |
| OpenXRCompositionLayer | 41/41 | 19/19 | 0/0 |
| OpenXRCompositionLayerCylinder | 8/8 | 4/4 | 0/0 |
| OpenXRCompositionLayerEquirect | 10/10 | 5/5 | 0/0 |
| OpenXRCompositionLayerQuad | 2/2 | 1/1 | 0/0 |
| OpenXRFoveatedInsetViewport | 2/2 | 0/0 | 0/0 |
| OpenXRHand | 10/10 | 5/5 | 0/0 |
| OpenXRRenderModel | 3/3 | 1/1 | 1/1 |
| OpenXRRenderModelManager | 4/4 | 2/2 | 2/2 |
| OpenXRVisibilityMask | 0/0 | 0/0 | 0/0 |
| OptionButton | 44/44 | 8/8 | 2/2 |
| Panel | 0/0 | 0/0 | 0/0 |
| PanelContainer | 0/0 | 0/0 | 0/0 |
| Parallax2D | 20/20 | 10/10 | 0/0 |
| ParallaxBackground | 12/12 | 6/6 | 0/0 |
| ParallaxLayer | 6/6 | 3/3 | 0/0 |
| Path2D | 2/2 | 1/1 | 0/0 |
| Path3D | 4/4 | 2/2 | 2/2 |
| PathFollow2D | 14/14 | 7/7 | 0/0 |
| PathFollow3D | 19/19 | 9/9 | 0/0 |
| PhysicalBone2D | 12/12 | 5/5 | 0/0 |
| PhysicalBone3D | 38/39 | 16/16 | 0/0 |
| PhysicalBoneSimulator3D | 5/5 | 0/0 | 0/0 |
| PhysicsBody2D | 6/6 | 0/0 | 0/0 |
| PhysicsBody3D | 8/8 | 6/6 | 0/0 |
| PinJoint2D | 12/12 | 6/6 | 0/0 |
| PinJoint3D | 2/2 | 0/0 | 0/0 |
| PointLight2D | 6/6 | 4/4 | 0/0 |
| Polygon2D | 38/38 | 16/16 | 0/0 |
| Popup | 0/0 | 0/0 | 1/1 |
| PopupMenu | 104/104 | 14/14 | 4/4 |
| PopupPanel | 0/0 | 0/0 | 0/0 |
| ProgressBar | 8/8 | 4/4 | 0/0 |
| Range | 23/24 | 10/10 | 2/2 |
| RayCast2D | 28/28 | 7/7 | 0/0 |
| RayCast3D | 35/35 | 10/10 | 0/0 |
| ReferenceRect | 6/6 | 3/3 | 0/0 |
| ReflectionProbe | 30/30 | 15/15 | 0/0 |
| RemoteTransform2D | 11/11 | 5/5 | 0/0 |
| RemoteTransform3D | 11/11 | 5/5 | 0/0 |
| ResourcePreloader | 6/6 | 1/1 | 0/0 |
| RetargetModifier3D | 14/14 | 4/4 | 0/0 |
| RichTextLabel | 147/147 | 34/34 | 4/4 |
| RigidBody2D | 60/61 | 23/23 | 5/5 |
| RigidBody3D | 61/62 | 23/23 | 5/5 |
| RootMotionView | 10/10 | 5/5 | 0/0 |
| ScrollBar | 2/2 | 1/1 | 1/1 |
| ScrollContainer | 27/27 | 12/12 | 2/2 |
| Separator | 0/0 | 0/0 | 0/0 |
| ShaderGlobalsOverride | 0/0 | 0/0 | 0/0 |
| ShapeCast2D | 36/36 | 10/10 | 0/0 |
| ShapeCast3D | 39/39 | 11/11 | 0/0 |
| Skeleton2D | 8/8 | 0/0 | 1/1 |
| Skeleton3D | 58/58 | 4/4 | 6/6 |
| SkeletonIK3D | 24/24 | 10/10 | 0/0 |
| SkeletonModifier3D | 5/9 | 2/2 | 1/1 |
| Slider | 10/10 | 5/5 | 2/2 |
| SliderJoint3D | 2/2 | 0/0 | 0/0 |
| SoftBody3D | 40/40 | 13/13 | 0/0 |
| SpinBox | 24/24 | 11/11 | 0/0 |
| SplineIK3D | 8/8 | 1/1 | 0/0 |
| SplitContainer | 27/27 | 12/12 | 3/3 |
| SpotLight3D | 0/0 | 4/4 | 0/0 |
| SpringArm3D | 12/12 | 4/4 | 0/0 |
| SpringBoneCollision3D | 9/9 | 4/4 | 0/0 |
| SpringBoneCollisionCapsule3D | 8/8 | 4/4 | 0/0 |
| SpringBoneCollisionPlane3D | 0/0 | 0/0 | 0/0 |
| SpringBoneCollisionSphere3D | 4/4 | 2/2 | 0/0 |
| SpringBoneSimulator3D | 83/83 | 3/3 | 0/0 |
| Sprite2D | 26/26 | 12/12 | 2/2 |
| Sprite3D | 14/14 | 7/7 | 2/2 |
| SpriteBase3D | 34/34 | 20/20 | 0/0 |
| StaticBody2D | 6/6 | 3/3 | 0/0 |
| StaticBody3D | 6/6 | 3/3 | 0/0 |
| StatusIndicator | 9/9 | 4/4 | 1/1 |
| SubViewport | 12/12 | 6/6 | 0/0 |
| SubViewportContainer | 6/7 | 3/3 | 0/0 |
| TabBar | 62/62 | 15/15 | 8/8 |
| TabContainer | 53/53 | 13/13 | 7/7 |
| TextEdit | 251/257 | 48/48 | 7/7 |
| TextureButton | 20/20 | 10/10 | 0/0 |
| TextureProgressBar | 26/26 | 16/16 | 0/0 |
| TextureRect | 10/10 | 5/5 | 0/0 |
| TileMap | 61/63 | 5/5 | 1/1 |
| TileMapLayer | 55/58 | 13/13 | 1/1 |
| Timer | 16/16 | 7/7 | 1/1 |
| TouchScreenButton | 19/19 | 9/9 | 2/2 |
| Trail3D | 32/32 | 15/15 | 0/0 |
| Tree | 72/72 | 16/16 | 15/15 |
| TwoBoneIK3D | 28/28 | 1/1 | 0/0 |
| VBoxContainer | 0/0 | 0/0 | 0/0 |
| VFlowContainer | 0/0 | 0/0 | 0/0 |
| VScrollBar | 0/0 | 0/0 | 0/0 |
| VSeparator | 0/0 | 0/0 | 0/0 |
| VSlider | 0/0 | 0/0 | 0/0 |
| VSplitContainer | 0/0 | 0/0 | 0/0 |
| VehicleBody3D | 6/6 | 3/3 | 0/0 |
| VehicleWheel3D | 34/34 | 14/14 | 0/0 |
| VideoStreamPlayer | 30/30 | 12/12 | 1/1 |
| Viewport | 130/130 | 50/50 | 2/2 |
| VirtualJoystick | 22/22 | 11/11 | 5/5 |
| VisibleOnScreenEnabler2D | 4/4 | 2/2 | 0/0 |
| VisibleOnScreenEnabler3D | 4/4 | 2/2 | 0/0 |
| VisibleOnScreenNotifier2D | 5/5 | 2/2 | 2/2 |
| VisibleOnScreenNotifier3D | 2/2 | 1/1 | 2/2 |
| VisualInstance3D | 12/13 | 3/3 | 0/0 |
| VoxelGI | 10/10 | 4/4 | 0/0 |
| Window | 141/142 | 42/42 | 16/16 |
| WorldEnvironment | 6/6 | 3/3 | 0/0 |
| XRAnchor3D | 2/2 | 0/0 | 0/0 |
| XRBodyModifier3D | 6/6 | 3/3 | 0/0 |
| XRCamera3D | 2/2 | 1/1 | 0/0 |
| XRController3D | 5/5 | 0/0 | 5/5 |
| XRFaceModifier3D | 4/4 | 2/2 | 0/0 |
| XRHandModifier3D | 4/4 | 2/2 | 0/0 |
| XRNode3D | 10/10 | 3/3 | 1/1 |
| XROrigin3D | 4/4 | 2/2 | 0/0 |

## Virtual callbacks by declaring class

These entries are excluded from the callable method count.

- `AnimationMixer` — `_post_process_key_value`
- `BaseButton` — `_pressed`, `_toggled`
- `CanvasItem` — `_draw`
- `CodeEdit` — `_confirm_code_completion`, `_filter_code_completion_candidates`, `_request_code_completion`
- `CollisionObject2D` — `_input_event`, `_mouse_enter`, `_mouse_exit`, `_mouse_shape_enter`, `_mouse_shape_exit`
- `CollisionObject3D` — `_input_event`, `_mouse_enter`, `_mouse_exit`
- `Container` — `_get_allowed_size_flags_horizontal`, `_get_allowed_size_flags_vertical`
- `Control` — `_accessibility_get_contextual_info`, `_can_drop_data`, `_drop_data`, `_get_accessibility_container_name`, `_get_cursor_shape`, `_get_drag_data`, `_get_maximum_size`, `_get_minimum_size`, `_get_tooltip`, `_get_tooltip_auto_translate_mode_at`, `_gui_input`, `_has_point`, `_make_custom_tooltip`, `_structured_text_parser`
- `GraphEdit` — `_get_connection_line`, `_is_in_input_hotzone`, `_is_in_output_hotzone`, `_is_node_hover_valid`
- `GraphNode` — `_draw_port`
- `Node` — `_enter_tree`, `_exit_tree`, `_get_accessibility_configuration_warnings`, `_get_configuration_warnings`, `_get_focused_accessibility_element`, `_input`, `_physics_process`, `_process`, `_ready`, `_shortcut_input`, `_unhandled_input`, `_unhandled_key_input`
- `PhysicalBone3D` — `_integrate_forces`
- `Range` — `_value_changed`
- `RigidBody2D` — `_integrate_forces`
- `RigidBody3D` — `_integrate_forces`
- `SkeletonModifier3D` — `_process_modification`, `_process_modification_with_delta`, `_skeleton_changed`, `_validate_bone_names`
- `SubViewportContainer` — `_propagate_input_event`
- `TextEdit` — `_backspace`, `_copy`, `_cut`, `_handle_unicode_input`, `_paste`, `_paste_primary_clipboard`
- `TileMap` — `_tile_data_runtime_update`, `_use_tile_data_runtime_update`
- `TileMapLayer` — `_tile_data_runtime_update`, `_update_cells`, `_use_tile_data_runtime_update`
- `VisualInstance3D` — `_get_aabb`
- `Window` — `_get_contents_minimum_size`
