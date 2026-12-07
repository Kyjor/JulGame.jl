using JulGame

const SDL2 = JulGame.SDL2
const Retro3D = JulGame.Retro3DModule

const DEMO_INTERNAL_WIDTH = 320
const DEMO_INTERNAL_HEIGHT = 200
const DEMO_WINDOW_WIDTH = 960
const DEMO_WINDOW_HEIGHT = 600
const DEMO_MOVE_SPEED = 3.0f0
const DEMO_TURN_SPEED = 2.2f0
const DEMO_COLLISION_RADIUS = 0.18f0
const DEMO_ENEMY_SPEED = 0.45f0
const DEMO_ENEMY_STOP_DISTANCE = 0.85f0
const DEMO_ENEMY_FLASH_SECONDS = 0.14f0
const DEMO_ENEMY_FLASH_COLOR = UInt32(0xffffffff)
const DEMO_SHOT_COOLDOWN = 0.20f0

@inline function set_demo_cell!(cells::Vector{UInt8}, width::Int, x::Int, y::Int, value::UInt8)
    @inbounds cells[(y - 1) * width + x] = value
    return nothing
end

function carve_demo_area!(cells::Vector{UInt8}, width::Int, x1::Int, y1::Int, x2::Int, y2::Int)
    for y in y1:y2, x in x1:x2
        set_demo_cell!(cells, width, x, y, 0x00)
    end
    return nothing
end

function make_demo_map()
    width = 24
    height = 18
    cells = fill(0x01, width * height)

    # Four outer rooms and a central room.
    carve_demo_area!(cells, width, 2, 2, 9, 8)
    carve_demo_area!(cells, width, 15, 2, 23, 8)
    carve_demo_area!(cells, width, 2, 11, 9, 17)
    carve_demo_area!(cells, width, 15, 11, 23, 17)
    carve_demo_area!(cells, width, 10, 8, 14, 10)

    # Doorways and corridors connecting the rooms.
    carve_demo_area!(cells, width, 9, 4, 15, 5)
    carve_demo_area!(cells, width, 5, 8, 6, 11)
    carve_demo_area!(cells, width, 18, 8, 19, 11)
    carve_demo_area!(cells, width, 9, 13, 15, 13)
    carve_demo_area!(cells, width, 11, 5, 13, 8)
    carve_demo_area!(cells, width, 11, 10, 13, 13)

    # Give perimeter walls and room pillars distinct palette indices.
    for x in 2:(width - 1)
        set_demo_cell!(cells, width, x, 1, 0x02)
        set_demo_cell!(cells, width, x, height, 0x03)
    end
    for y in 2:(height - 1)
        set_demo_cell!(cells, width, 1, y, 0x04)
        set_demo_cell!(cells, width, width, y, 0x05)
    end
    set_demo_cell!(cells, width, 4, 4, 0x02)
    set_demo_cell!(cells, width, 7, 5, 0x03)
    set_demo_cell!(cells, width, 7, 6, 0x03)
    set_demo_cell!(cells, width, 17, 4, 0x04)
    set_demo_cell!(cells, width, 21, 6, 0x05)
    set_demo_cell!(cells, width, 4, 13, 0x03)
    set_demo_cell!(cells, width, 7, 15, 0x04)
    set_demo_cell!(cells, width, 17, 13, 0x05)
    set_demo_cell!(cells, width, 21, 15, 0x02)
    set_demo_cell!(cells, width, 12, 9, 0x04)

    return Retro3D.Retro3DMap(width, height, cells)
end

@inline function demo_key_down(keyboard::Ptr{UInt8}, scancode::SDL2.SDL_Scancode)::Bool
    return unsafe_load(keyboard, Int32(scancode) + 1) != 0
end

@inline function demo_walkable(map::Retro3D.Retro3DMap, x::Float32, y::Float32)::Bool
    cell_x = floor(Int32, x) + Int32(1)
    cell_y = floor(Int32, y) + Int32(1)
    return Retro3D.map_in_bounds(map, cell_x, cell_y) && Retro3D.tile_at(map, cell_x, cell_y) == 0x00
end

@inline function demo_can_stand(map::Retro3D.Retro3DMap, x::Float32, y::Float32)::Bool
    radius = DEMO_COLLISION_RADIUS
    return demo_walkable(map, x - radius, y - radius) &&
           demo_walkable(map, x + radius, y - radius) &&
           demo_walkable(map, x - radius, y + radius) &&
           demo_walkable(map, x + radius, y + radius)
end

mutable struct DemoEnemy
    sprite::Retro3D.Retro3DSprite
    health::Int32
    speed::Float32
    flash_remaining::Float32
    base_color::UInt32
end

DemoEnemy(sprite::Retro3D.Retro3DSprite) =
    DemoEnemy(sprite, Int32(3), DEMO_ENEMY_SPEED, 0.0f0, sprite.color)

function update_enemy!(enemy::DemoEnemy, camera::Retro3D.Retro3DCamera, map::Retro3D.Retro3DMap, dt::Float32)
    if enemy.flash_remaining > 0.0f0
        enemy.flash_remaining = max(0.0f0, enemy.flash_remaining - dt)
        if enemy.flash_remaining == 0.0f0 && enemy.sprite.active
            enemy.sprite.color = enemy.base_color
        end
    end

    enemy.sprite.active || return nothing
    delta_x = camera.x - enemy.sprite.x
    delta_y = camera.y - enemy.sprite.y
    distance_squared = delta_x * delta_x + delta_y * delta_y
    stop_distance = DEMO_ENEMY_STOP_DISTANCE
    if distance_squared <= stop_distance * stop_distance
        return nothing
    end

    distance = sqrt(distance_squared)
    step = min(enemy.speed * max(dt, 0.0f0), distance - stop_distance)
    move_x = delta_x / distance * step
    move_y = delta_y / distance * step
    candidate_x = enemy.sprite.x + move_x
    if demo_can_stand(map, candidate_x, enemy.sprite.y)
        enemy.sprite.x = candidate_x
    end
    candidate_y = enemy.sprite.y + move_y
    if demo_can_stand(map, enemy.sprite.x, candidate_y)
        enemy.sprite.y = candidate_y
    end
    return nothing
end

function fire_demo_shot!(enemy::DemoEnemy, map::Retro3D.Retro3DMap, camera::Retro3D.Retro3DCamera, sprites::Retro3D.Retro3DSpriteBuffer)
    target_index = Retro3D.cast_hitscan(map, camera, sprites)
    if target_index == 0
        return false
    end

    target = @inbounds sprites.sprites[Int(target_index)]
    if target === enemy.sprite
        enemy.health -= Int32(1)
        enemy.flash_remaining = DEMO_ENEMY_FLASH_SECONDS
        enemy.sprite.color = DEMO_ENEMY_FLASH_COLOR
        if enemy.health <= 0
            enemy.sprite.active = false
        end
    else
        target.active = false
    end
    return true
end

function draw_demo_crosshair!(renderer::Retro3D.Retro3DRenderer)
    width = Int(renderer.width)
    height = Int(renderer.height)
    center_x = (width - 1) ÷ 2
    center_y = (height - 1) ÷ 2
    framebuffer = renderer.framebuffer
    @inbounds for offset in -4:4
        framebuffer[center_y * width + center_x + offset + 1] = DEMO_ENEMY_FLASH_COLOR
        framebuffer[(center_y + offset) * width + center_x + 1] = DEMO_ENEMY_FLASH_COLOR
    end
    return nothing
end

function update_demo_camera!(camera::Retro3D.Retro3DCamera, map::Retro3D.Retro3DMap, keyboard::Ptr{UInt8}, delta_time::Float32)
    forward = (demo_key_down(keyboard, SDL2.SDL_SCANCODE_W) ? 1.0f0 : 0.0f0) -
              (demo_key_down(keyboard, SDL2.SDL_SCANCODE_S) ? 1.0f0 : 0.0f0)
    sideways = (demo_key_down(keyboard, SDL2.SDL_SCANCODE_D) ? 1.0f0 : 0.0f0) -
               (demo_key_down(keyboard, SDL2.SDL_SCANCODE_A) ? 1.0f0 : 0.0f0)

    movement_length_squared = forward * forward + sideways * sideways
    if movement_length_squared > 0.0f0
        movement_scale = DEMO_MOVE_SPEED * delta_time / sqrt(movement_length_squared)
        sine, cosine = sincos(camera.heading)
        delta_x = (cosine * forward - sine * sideways) * movement_scale
        delta_y = (sine * forward + cosine * sideways) * movement_scale

        candidate_x = camera.x + delta_x
        if demo_can_stand(map, candidate_x, camera.y)
            camera.x = candidate_x
        end
        candidate_y = camera.y + delta_y
        if demo_can_stand(map, camera.x, candidate_y)
            camera.y = candidate_y
        end
    end

    turn_left = demo_key_down(keyboard, SDL2.SDL_SCANCODE_LEFT) || demo_key_down(keyboard, SDL2.SDL_SCANCODE_Q)
    turn_right = demo_key_down(keyboard, SDL2.SDL_SCANCODE_RIGHT) || demo_key_down(keyboard, SDL2.SDL_SCANCODE_E)
    turn_direction = (turn_right ? 1.0f0 : 0.0f0) - (turn_left ? 1.0f0 : 0.0f0)
    if turn_direction != 0.0f0
        Retro3D.rotate!(camera, turn_direction * DEMO_TURN_SPEED * delta_time)
    end
    return nothing
end

function run_retro3d_demo()
    init_result = SDL2.SDL_Init(SDL2.SDL_INIT_VIDEO | SDL2.SDL_INIT_EVENTS | SDL2.SDL_INIT_TIMER)
    if init_result != 0
        error("Failed to initialize SDL: $(unsafe_string(SDL2.SDL_GetError()))")
    end

    window = C_NULL
    renderer = C_NULL
    render_pass = nothing
    try
        window = SDL2.SDL_CreateWindow(
            "JulGame Retro3D Demo — WASD move, A/D strafe, Q/E or arrows turn, Esc quit",
            SDL2.SDL_WINDOWPOS_CENTERED,
            SDL2.SDL_WINDOWPOS_CENTERED,
            DEMO_WINDOW_WIDTH,
            DEMO_WINDOW_HEIGHT,
            SDL2.SDL_WINDOW_SHOWN,
        )
        if window == C_NULL
            error("Failed to create demo window: $(unsafe_string(SDL2.SDL_GetError()))")
        end

        renderer_flags = SDL2.SDL_RENDERER_ACCELERATED | SDL2.SDL_RENDERER_PRESENTVSYNC
        renderer = SDL2.SDL_CreateRenderer(window, -1, renderer_flags)
        if renderer == C_NULL
            renderer = SDL2.SDL_CreateRenderer(window, -1, SDL2.SDL_RENDERER_SOFTWARE)
        end
        if renderer == C_NULL
            error("Failed to create demo renderer: $(unsafe_string(SDL2.SDL_GetError()))")
        end

        JulGame.Renderer = renderer
        SDL2.SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255)

        map = make_demo_map()
        camera = Retro3D.Retro3DCamera(4.5f0, 4.5f0; heading=0.0f0)
        raycaster = Retro3D.Retro3DRenderer(map, camera, DEMO_INTERNAL_WIDTH, DEMO_INTERNAL_HEIGHT; max_sprites=8)
        enemy_sprite = Retro3D.Retro3DSprite(7.5f0, 3.5f0, 1.0f0, UInt32(0xe94f37ff))
        enemy = DemoEnemy(enemy_sprite)
        Retro3D.add_sprite!(raycaster, enemy_sprite)
        Retro3D.add_sprite!(raycaster, Retro3D.Retro3DSprite(7.5f0, 3.1f0, 0.9f0, UInt32(0x30d5c8ff)))
        Retro3D.add_sprite!(raycaster, Retro3D.Retro3DSprite(8.5f0, 4.5f0, 0.9f0, UInt32(0xffd166ff)))
        destination = SDL2.SDL_Rect(0, 0, DEMO_WINDOW_WIDTH, DEMO_WINDOW_HEIGHT)
        render_pass = Retro3D.create_render_pass(
            raycaster,
            destination;
            renderer=renderer,
            after_render! = draw_demo_crosshair!,
        )

        @info "Retro3D demo controls" movement="W/S forward/back, A/D strafe" turning="Q/E or Left/Right" fire="Space" quit="Esc"

        event_ref = Ref{SDL2.SDL_Event}()
        keyboard = SDL2.SDL_GetKeyboardState(C_NULL)
        frequency = Float64(SDL2.SDL_GetPerformanceFrequency())
        previous_frame = SDL2.SDL_GetPerformanceCounter()
        report_start = previous_frame
        frames_since_report = 0
        shot_cooldown = 0.0f0
        running = true

        while running
            while SDL2.SDL_PollEvent(event_ref) != 0
                if event_ref[].type == SDL2.SDL_QUIT
                    running = false
                end
            end
            running || break

            current_frame = SDL2.SDL_GetPerformanceCounter()
            delta_time = Float32(Float64(current_frame - previous_frame) / frequency)
            previous_frame = current_frame
            delta_time = min(delta_time, 0.05f0)

            if demo_key_down(keyboard, SDL2.SDL_SCANCODE_ESCAPE)
                break
            end
            update_demo_camera!(camera, map, keyboard, delta_time)
            update_enemy!(enemy, camera, map, delta_time)

            shot_cooldown = max(0.0f0, shot_cooldown - delta_time)
            if demo_key_down(keyboard, SDL2.SDL_SCANCODE_SPACE) && shot_cooldown <= 0.0f0
                fire_demo_shot!(enemy, map, camera, raycaster.sprite_buffer)
                shot_cooldown = DEMO_SHOT_COOLDOWN
            end

            SDL2.SDL_RenderClear(renderer)
            JulGame.Rendering.render_world_passes!()
            SDL2.SDL_RenderPresent(renderer)

            frames_since_report += 1
            report_now = SDL2.SDL_GetPerformanceCounter()
            report_elapsed = Float64(report_now - report_start) / frequency
            if report_elapsed >= 1.0
                fps = frames_since_report / report_elapsed
                average_frame_ms = 1000.0 * report_elapsed / frames_since_report
                @info "Retro3D demo performance" fps=round(fps, digits=1) average_frame_ms=round(average_frame_ms, digits=2)
                report_start = report_now
                frames_since_report = 0
            end
        end
    finally
        if render_pass !== nothing
            Retro3D.destroy_render_pass!(render_pass)
        end
        if renderer != C_NULL
            SDL2.SDL_DestroyRenderer(renderer)
        end
        JulGame.Renderer = C_NULL
        if window != C_NULL
            SDL2.SDL_DestroyWindow(window)
        end
        SDL2.SDL_Quit()
    end
    return nothing
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    run_retro3d_demo()
end
