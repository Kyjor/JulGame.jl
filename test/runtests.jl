using Test

ROOTDIR = joinpath(@__DIR__, "..")
EXAMPLEGAMEDIR = joinpath(ROOTDIR, "examples")
SMOKETESTDIR = joinpath(@__DIR__, "projects", "SmokeTest")
PROFILINGTESTDIR = joinpath(@__DIR__, "projects", "ProfilingTest")
include(joinpath(SMOKETESTDIR, "src", "SmokeTest.jl"))
include(joinpath(PROFILINGTESTDIR, "Platformer", "src", "Platformer.jl"))

@testset "All tests" begin
    cd(joinpath(@__DIR__, "projects", "ProfilingTest", "Platformer", "src"))
    @testset "Platformer" begin
     #   @test PlatformerModule.run_platformer() == 0
    end

    include("math/mathtests.jl")
    include("engine/static_ui_hit_test.jl")
    include("engine/retro3d_raycast.jl")
    
    cd(joinpath(SMOKETESTDIR, "src"))
    @test SmokeTest.run(SMOKETESTDIR, Test) == 0
end