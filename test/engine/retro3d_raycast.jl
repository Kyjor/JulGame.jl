using Test
using JulGame

const Retro3D = JulGame.Retro3DModule

function retro3d_test_map()
    cells = UInt8[
        1, 1, 1, 1, 1,
        1, 0, 0, 0, 1,
        1, 0, 0, 0, 1,
        1, 0, 0, 0, 1,
        1, 1, 1, 1, 1,
    ]
    return Retro3D.Retro3DMap(5, 5, cells)
end

function retro3d_open_map(width::Int, height::Int)
    cells = fill(UInt8(0), width * height)
    for x in 1:width
        cells[x] = 0x01
        cells[(height - 1) * width + x] = 0x01
    end
    for y in 1:height
        cells[(y - 1) * width + 1] = 0x01
        cells[(y - 1) * width + width] = 0x01
    end
    return Retro3D.Retro3DMap(width, height, cells)
end

@testset "Retro3D map bounds" begin
    map = retro3d_test_map()
    @test map.width == 5
    @test map.height == 5
    @test Retro3D.map_in_bounds(map, 1, 1)
    @test Retro3D.map_in_bounds(map, 5, 5)
    @test !Retro3D.map_in_bounds(map, 0, 1)
    @test !Retro3D.map_in_bounds(map, 6, 5)
    @test Retro3D.tile_at(map, 3, 3) == 0x00
    @test Retro3D.tile_at(map, 0, 3) == 0x00
    @test_throws ArgumentError Retro3D.Retro3DMap(0, 5, UInt8[])
    @test_throws ArgumentError Retro3D.Retro3DMap(5, 5, UInt8[0x00])
end

@testset "Retro3D DDA ray hits" begin
    map = retro3d_test_map()
    camera = Retro3D.Retro3DCamera(2.5f0, 2.5f0; heading=0.0f0)
    hit = Retro3D.cast_ray(map, camera)

    @test hit.tile == 0x01
    @test hit.side == 0x00
    @test hit.distance ≈ 1.5f0
end

@testset "Retro3D camera movement" begin
    camera = Retro3D.Retro3DCamera(1.0f0, 1.0f0; heading=0.0f0)
    Retro3D.move_forward!(camera, 1.0f0)
    @test camera.x ≈ 2.0f0
    @test camera.y ≈ 1.0f0

    Retro3D.strafe!(camera, 1.0f0)
    @test camera.x ≈ 2.0f0
    @test camera.y ≈ 2.0f0

    Retro3D.rotate!(camera, Float32(pi / 2))
    @test camera.heading ≈ Float32(pi / 2)
end

@testset "Retro3D hitscan sprite targeting" begin
    map = retro3d_open_map(8, 8)
    camera = Retro3D.Retro3DCamera(2.5f0, 3.5f0; heading=0.0f0)
    sprites = Retro3D.Retro3DSpriteBuffer(2)
    Retro3D.add_sprite!(sprites, Retro3D.Retro3DSprite(5.5f0, 3.5f0, 1.0f0, UInt32(0xe94f37ff)))

    @test Retro3D.cast_hitscan(map, camera, sprites) == 1

    off_center = Retro3D.Retro3DSpriteBuffer(1)
    Retro3D.add_sprite!(off_center, Retro3D.Retro3DSprite(5.5f0, 4.5f0, 1.0f0, UInt32(0x30d5c8ff)))
    @test Retro3D.cast_hitscan(map, camera, off_center) == 0
end

@testset "Retro3D hitscan is blocked by walls" begin
    width = 7
    height = 5
    cells = fill(UInt8(0), width * height)
    for x in 1:width
        cells[x] = 0x01
        cells[(height - 1) * width + x] = 0x01
    end
    for y in 1:height
        cells[(y - 1) * width + 1] = 0x01
        cells[(y - 1) * width + width] = 0x01
    end
    cells[(3 - 1) * width + 4] = 0x02
    map = Retro3D.Retro3DMap(width, height, cells)
    camera = Retro3D.Retro3DCamera(2.5f0, 2.5f0; heading=0.0f0)
    sprites = Retro3D.Retro3DSpriteBuffer(1)
    Retro3D.add_sprite!(sprites, Retro3D.Retro3DSprite(5.5f0, 2.5f0, 1.0f0, UInt32(0xe94f37ff)))

    @test Retro3D.cast_hitscan(map, camera, sprites) == 0
end

@testset "Retro3D billboard projection" begin
    map = retro3d_open_map(8, 8)
    camera = Retro3D.Retro3DCamera(2.5f0, 3.5f0; heading=0.0f0)
    renderer = Retro3D.Retro3DRenderer(map, camera, 32, 24; max_sprites=2)
    sprite_color = UInt32(0xe94f37ff)
    Retro3D.add_sprite!(renderer, Retro3D.Retro3DSprite(5.5f0, 4.5f0, 1.0f0, sprite_color))

    @test Retro3D.render_frame!(renderer) === nothing
    @test renderer.framebuffer[12 * 32 + 25 + 1] == sprite_color
    @test renderer.framebuffer[12 * 32 + 16 + 1] != sprite_color
end

@testset "Retro3D billboard wall occlusion" begin
    width = 7
    height = 5
    cells = fill(UInt8(0), width * height)
    for x in 1:width
        cells[x] = 0x01
        cells[(height - 1) * width + x] = 0x01
    end
    for y in 1:height
        cells[(y - 1) * width + 1] = 0x01
        cells[(y - 1) * width + width] = 0x01
    end
    cells[(3 - 1) * width + 4] = 0x02
    map = Retro3D.Retro3DMap(width, height, cells)
    camera = Retro3D.Retro3DCamera(2.5f0, 2.5f0; heading=0.0f0)
    renderer = Retro3D.Retro3DRenderer(map, camera, 32, 24; max_sprites=2)
    sprite_color = UInt32(0x30d5c8ff)
    Retro3D.add_sprite!(renderer, Retro3D.Retro3DSprite(5.5f0, 2.5f0, 1.0f0, sprite_color))

    Retro3D.render_frame!(renderer)
    @test renderer.column_depth[16] ≈ 0.5f0
    @test renderer.framebuffer[12 * 32 + 16 + 1] != sprite_color
    @test !any(==(sprite_color), renderer.framebuffer)
end

@testset "Retro3D sprite rendering uses preallocated scratch" begin
    map = retro3d_open_map(8, 8)
    camera = Retro3D.Retro3DCamera(2.5f0, 3.5f0; heading=0.0f0)
    renderer = Retro3D.Retro3DRenderer(map, camera, 32, 24; max_sprites=4)
    Retro3D.add_sprite!(renderer, Retro3D.Retro3DSprite(5.5f0, 3.5f0, 1.0f0, UInt32(0xe94f37ff)))
    Retro3D.add_sprite!(renderer, Retro3D.Retro3DSprite(6.5f0, 5.0f0, 0.7f0, UInt32(0x30d5c8ff)))

    Retro3D.render_frame!(renderer)
    allocated_bytes = @allocated Retro3D.render_frame!(renderer)
    @test allocated_bytes == 0
    @test renderer.sprite_buffer.count == 2
    @test renderer.sprite_buffer.sorted_depths[1] >= renderer.sprite_buffer.sorted_depths[2]
end

@testset "Retro3D in-place frame rendering" begin
    renderer = Retro3D.Retro3DRenderer(
        retro3d_test_map(),
        Retro3D.Retro3DCamera(2.5f0, 2.5f0; heading=0.0f0),
        8,
        8,
    )

    @test Retro3D.render_frame!(renderer) === nothing
    @test length(renderer.framebuffer) == 64
    @test length(renderer.column_depth) == 8
    @test renderer.column_depth[4] ≈ 1.5f0
    @test any(!=(0x263d5cff), renderer.framebuffer)

    Retro3D.render_frame!(renderer)
    allocated_bytes = @allocated Retro3D.render_frame!(renderer)
    @test allocated_bytes == 0
end

module Retro3DAITelemetryTests
using Test
using JulGame

const Retro3D = JulGame.Retro3DModule
include("../../examples/retro3d_demo_ai.jl")
using .Retro3DDemoAI

@testset "Retro3D demo telemetry rolling profile" begin
    telemetry = PlayerTelemetry(2)
    record_player_telemetry!(telemetry, -1.0f0, 0.0f0, 4.0f0)
    record_player_telemetry!(telemetry, -1.0f0, -1.0f0, 6.0f0)

    @test player_strafe_bias(telemetry) ≈ -1.0f0
    @test player_forward_bias(telemetry) ≈ -0.5f0
    @test player_retreat_bias(telemetry) ≈ 0.5f0
    @test average_engagement_distance(telemetry) ≈ 5.0f0

    record_player_telemetry!(telemetry, 1.0f0, 1.0f0, 2.0f0)
    @test player_strafe_bias(telemetry) ≈ 0.0f0
    @test player_forward_bias(telemetry) ≈ 0.0f0
    @test average_engagement_distance(telemetry) ≈ 4.0f0

    record_player_telemetry!(telemetry, 0.0f0, 0.0f0, 4.0f0)
    allocated_bytes = @allocated record_player_telemetry!(telemetry, 0.5f0, -0.5f0, 3.0f0)
    @test allocated_bytes == 0
end

function ai_test_open_map()
    width = 8
    height = 8
    cells = fill(UInt8(0), width * height)
    for x in 1:width
        cells[x] = 0x01
        cells[(height - 1) * width + x] = 0x01
    end
    for y in 1:height
        cells[(y - 1) * width + 1] = 0x01
        cells[(y - 1) * width + width] = 0x01
    end
    return Retro3D.Retro3DMap(width, height, cells)
end

@testset "Retro3D demo AI frame update uses preallocated state" begin
    map = ai_test_open_map()
    camera = Retro3D.Retro3DCamera(2.5f0, 3.5f0; heading=0.0f0)
    sprite = Retro3D.Retro3DSprite(5.5f0, 3.5f0, 1.0f0, DEMO_ENEMY_PURSUIT_COLOR)
    enemy = DemoEnemy(sprite)
    for _ in 1:12
        record_enemy_telemetry!(enemy, camera, 1.0f0, 0.0f0)
    end
    enemy.last_logged_mode = 0x01

    update_enemy!(enemy, camera, map, 1.0f0 / 60.0f0)
    @test enemy.tactic_color == DEMO_ENEMY_FLANK_COLOR
    @test sprite.color == DEMO_ENEMY_FLANK_COLOR

    allocated_bytes = @allocated update_enemy!(enemy, camera, map, 1.0f0 / 60.0f0)
    @test allocated_bytes == 0
end
end
