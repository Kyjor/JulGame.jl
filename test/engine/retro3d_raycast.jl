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
