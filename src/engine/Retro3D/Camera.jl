const _RETRO3D_TAU = 2.0f0 * Float32(pi)
const _RETRO3D_DEFAULT_FOV = Float32(pi / 3)

mutable struct Retro3DCamera
    x::Float32
    y::Float32
    heading::Float32
    fov::Float32

    function Retro3DCamera(x::Real, y::Real; heading::Real=0.0f0, fov::Real=_RETRO3D_DEFAULT_FOV)
        x32 = Float32(x)
        y32 = Float32(y)
        heading32 = Float32(heading)
        fov32 = Float32(fov)
        if !isfinite(x32) || !isfinite(y32) || !isfinite(heading32)
            throw(ArgumentError("Retro3DCamera position and heading must be finite"))
        end
        if !isfinite(fov32) || fov32 <= 0.0f0 || fov32 >= Float32(pi)
            throw(ArgumentError("Retro3DCamera FOV must be between zero and pi radians"))
        end
        return new(x32, y32, mod(heading32, _RETRO3D_TAU), fov32)
    end
end

Retro3DCamera() = Retro3DCamera(1.5f0, 1.5f0)

function move_forward!(camera::Retro3DCamera, distance::Real)
    amount = Float32(distance)
    sine, cosine = sincos(camera.heading)
    camera.x += cosine * amount
    camera.y += sine * amount
    return camera
end

function strafe!(camera::Retro3DCamera, distance::Real)
    amount = Float32(distance)
    sine, cosine = sincos(camera.heading)
    camera.x -= sine * amount
    camera.y += cosine * amount
    return camera
end

function rotate!(camera::Retro3DCamera, radians::Real)
    camera.heading = mod(camera.heading + Float32(radians), _RETRO3D_TAU)
    return camera
end
