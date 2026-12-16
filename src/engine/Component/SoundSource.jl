module SoundSourceModule
    using ..Component.JulGame
    import ..Component
    
    export SoundSource
    struct SoundSource
        channel::Int
        isMusic::Bool
        path::String
        playOnStart::Bool
        volume::Int
    end

    export InternalSoundSource
    mutable struct InternalSoundSource
        path::String
        isMusic::Bool
        channel::Int
        isPlaying::Bool
        playOnStart::Bool
        parent::JulGame.IEntity
        sound::Union{Ptr{Nothing}, Ptr{SDL2.LibSDL2._Mix_Music}, Ptr{SDL2.LibSDL2.Mix_Chunk}}
        volume::Int

        # Music
        function InternalSoundSource(@nospecialize(parent::JulGame.IEntity), path::String, channel::Int = -1, volume::Int = -1, isMusic::Bool = false, playOnStart::Bool = false)
            this = new()
            if JulGame.is_wasm_target()
                this.channel = channel
                this.isMusic = isMusic
                this.parent = parent
                this.path = path
                this.sound = C_NULL
                this.volume = volume
                this.isPlaying = false
                this.playOnStart = playOnStart
                return this
            end

            SDL2.SDL_ClearError()
            fullPath = joinpath(JulGame.BasePath, "assets", "sounds", path)
            sound = C_NULL
            if length(path) > 0
                sound = load_sound_sdl(path, isMusic)
            end
            error = unsafe_string(SDL2.SDL_GetError())

            if (sound == C_NULL || length(error) > 0) && length(path) > 0
                JulGame.print_line(fullPath)
                JulGame.print_line("Error loading file at $path. SDL Error: $(error)")
                SDL2.SDL_ClearError()
            end
            
            # Convert channel and volume to Int32
            isMusic ? SDL2.Mix_VolumeMusic(Math.TypeConversions.safe_int32_convert(clamp(volume, 0, 128))) : SDL2.Mix_Volume(channel, Math.TypeConversions.safe_int32_convert(clamp(volume, 0, 128)))

            this.channel = channel
            this.isMusic = isMusic
            this.parent = parent
            this.path = path
            this.sound = sound
            this.volume = volume
            this.isPlaying = false
            this.playOnStart = playOnStart

            return this
        end
    end

    function Component.toggle_sound(this::Union{InternalSoundSource, Nothing}, loops = 0)
        @static if JulGame.WASM_BUILD
            return nothing
        else
        if this === nothing
            @warn "toggle_sound: SoundSource is nothing"
            return
        end
        @debug("toggle_sound: Toggling sound from $(this.path), isMusic: $(this.isMusic), loops: $(loops)")
        if JGStaticModule.LIB_AVAILABLE
            ccall(
                (:static_toggle_sound, JGStaticModule.LIB_PATH),
                Cvoid,
                (Ptr{Cvoid}, Ptr{Cvoid}, Int32),
                pointer_from_objref(this),
                Ptr{Cvoid}(this.sound),
                Int32(loops),
            )
            return
        end
        try
            if this.isMusic
                if SDL2.Mix_PlayingMusic() == 0
                    SDL2.Mix_PlayMusic( this.sound, Math.TypeConversions.safe_int32_convert(-1) )
                    this.isPlaying = true
                else
                    if SDL2.Mix_PausedMusic() == 1 
                        SDL2.Mix_ResumeMusic()
                        this.isPlaying = true
                    else
                        SDL2.Mix_PauseMusic()
                        this.isPlaying = false
                    end
                end
            else
                if SDL2.Mix_PlayChannel(Math.TypeConversions.safe_int32_convert(this.channel), this.sound, Math.TypeConversions.safe_int32_convert(loops)) == -1
                    @error "toggle_sound: Error playing channel $(unsafe_string(SDL2.SDL_GetError()))"
                    throw(e)
                end
            end
        catch e
            @error "toggle_sound: Error in toggle_sound" exception=(e, catch_backtrace())
        end
        end
    end

    function Component.stop_music(this::InternalSoundSource)
        @static if JulGame.WASM_BUILD
            return nothing
        else
        @debug("stop_music: Stopping music from $(this.path)")
        if JGStaticModule.LIB_AVAILABLE
            ccall((:static_stop_music, JGStaticModule.LIB_PATH), Int32, ())
            return
        end
        SDL2.Mix_HaltMusic()
        return nothing
        end
    end

    function Component.load_sound(this::InternalSoundSource, soundPath::String, isMusic::Bool)
        @static if JulGame.WASM_BUILD
            this.isMusic = isMusic
            this.path = soundPath
            this.sound = C_NULL
            return nothing
        else
        @debug("load_sound: Loading sound from $(soundPath), isMusic: $(isMusic)")
        if JGStaticModule.LIB_AVAILABLE
            base_path = JulGame.BasePath
            loaded = GC.@preserve base_path soundPath ccall(
                (:static_load_sound_source, JGStaticModule.LIB_PATH),
                Ptr{Cvoid},
                (Ptr{Cvoid}, Int32, Ptr{UInt8}, Ptr{UInt8}),
                pointer_from_objref(this),
                Int32(isMusic),
                pointer(base_path),
                pointer(soundPath),
            )
            this.sound = loaded
            if loaded == C_NULL
                return
            end
            this.path = soundPath
            return
        end
        this.isMusic = isMusic
        SDL2.SDL_ClearError()
        this.sound = load_sound_sdl(soundPath, isMusic)
        error = unsafe_string(SDL2.SDL_GetError())
        if length(error) > 0
            JulGame.print_line(string("Couldn't open sound! SDL Error: ", error))
            SDL2.SDL_ClearError()
            this.sound = C_NULL
            return
        end
        this.path = soundPath
        return nothing
        end
    end

    function load_sound_sdl(soundPath::String, isMusic::Bool)
        @static if JulGame.WASM_BUILD
            return C_NULL
        else
        @debug("load_sound_sdl: Loading sound from $(soundPath), isMusic: $(isMusic)")
        if JGStaticModule.LIB_AVAILABLE
            base_path = JulGame.BasePath
            return GC.@preserve base_path soundPath ccall(
                (:static_load_sound, JGStaticModule.LIB_PATH),
                Ptr{Cvoid},
                (Int32, Ptr{UInt8}, Ptr{UInt8}),
                Int32(isMusic),
                pointer(base_path),
                pointer(soundPath),
            )
        end
        if haskey(JulGame.AUDIO_CACHE, get_comma_separated_path(soundPath))
            raw_data = JulGame.AUDIO_CACHE[get_comma_separated_path(soundPath)]
            rw = SDL2.SDL_RWFromConstMem(pointer(raw_data), length(raw_data))
            if rw != C_NULL
                @debug("loading sound from cache")
                @debug("comma separated path: ", get_comma_separated_path(soundPath))
                return isMusic ? SDL2.Mix_LoadMUS_RW(rw, 1) : SDL2.Mix_LoadWAV_RW(rw, 1)
            end
        end
        @debug "load_sound_sdl: Loading sound from disk, there are $(length(JulGame.AUDIO_CACHE)) sounds in cache"

        fullPath = joinpath(JulGame.BasePath, "assets", "sounds", soundPath)
        return isMusic ? SDL2.Mix_LoadMUS(fullPath) : SDL2.Mix_LoadWAV(fullPath)
        end
    end

    function get_comma_separated_path(path::String)
        # Normalize the path to use forward slashes
        normalized_path = replace(path, '\\' => '/')
        
        # Split the path into components
        parts = split(normalized_path, '/')
        
        result = join(parts[1:length(parts)], ",")
    
        return result  
    end

    function Component.unload_sound(this::InternalSoundSource)
        @static if JulGame.WASM_BUILD
            this.sound = C_NULL
            return nothing
        else
        @debug("unload_sound: Unloading sound from $(this.path), isMusic: $(this.isMusic)")
        if JGStaticModule.LIB_AVAILABLE
            ccall(
                (:static_unload_sound, JGStaticModule.LIB_PATH),
                Cvoid,
                (Int32, Ptr{Cvoid}),
                Int32(this.isMusic),
                Ptr{Cvoid}(this.sound),
            )
            this.sound = C_NULL
            return
        end
        if this.isMusic
            SDL2.Mix_FreeMusic(this.sound)
        else
            SDL2.Mix_FreeChunk(this.sound)
        end
        this.sound = C_NULL
        return nothing
        end
    end

    function Component.set_volume(this::InternalSoundSource, volume::Int = 128, channel::Int = -1)
        this.volume = clamp(volume, 0, 128)
        this.channel = clamp(channel, -1, 128)
        @static if JulGame.WASM_BUILD
            return nothing
        else
        @debug("set_volume: Setting volume for $(this.path), isMusic: $(this.isMusic), volume: $(volume), channel: $(channel)")
        # Convert volume to Int32 for SDL
        this.volume = clamp(volume, 0, 128)
        this.channel = clamp(channel, -1, 128)
        @debug "set_volume: Setting volume for $(this.path), isMusic: $(this.isMusic), volume: $(this.volume), channel: $(this.channel)"
        if JGStaticModule.LIB_AVAILABLE
            ccall(
                (:static_set_volume, JGStaticModule.LIB_PATH),
                Int32,
                (Int32, Int32, Int32),
                Int32(this.isMusic),
                Int32(this.channel),
                Int32(this.volume),
            )
            return
        end
        this.isMusic ? SDL2.Mix_VolumeMusic(Math.TypeConversions.safe_int32_convert(this.volume)) : SDL2.Mix_Volume(this.channel, Math.TypeConversions.safe_int32_convert(this.volume))
        return nothing
        end
    end

    """
    Seconds into the music that is currently playing, or -1.0 if this isn't music, isn't loaded, or the
    format can't report a position.
    """
    function Component.get_music_position(this::InternalSoundSource)::Float64
        @static if JulGame.WASM_BUILD
            return -1.0
        else
        (this.isMusic && this.sound != C_NULL) || return -1.0
        return Float64(SDL2.Mix_GetMusicPosition(this.sound))
        end
    end

    """
    Play the sound. For music, `start_position` (seconds) starts playback part way through the track; it
    falls back to playing from the start if SDL_mixer can't seek there.
    """
    function Component.play(this::InternalSoundSource, loops::Int = 0; start_position::Real = 0.0)
        @static if JulGame.WASM_BUILD
            return nothing
        else
        # Convert loops to Int32
        loops = Math.TypeConversions.safe_int32_convert(loops)
        
        @debug("play: Playing sound from $(this.path), isMusic: $(this.isMusic), channel: $(this.channel), loops: $(loops), start_position: $(start_position)")
        if this.isMusic && start_position > 0 && SDL2.Mix_FadeInMusicPos(this.sound, -1, 0, Float64(start_position)) == 0
            return
        end
        if JGStaticModule.LIB_AVAILABLE
            ccall(
                (:static_play_sound, JGStaticModule.LIB_PATH),
                Int32,
                (Int32, Ptr{Cvoid}, Int32, Int32),
                Int32(this.isMusic),
                Ptr{Cvoid}(this.sound),
                Int32(this.channel),
                Int32(loops),
            )
            return
        end
        if this.isMusic
            SDL2.Mix_PlayMusic(this.sound, -1)
        else
            SDL2.Mix_PlayChannel(this.channel, this.sound, loops)
        end
        return nothing
        end
    end

    function set_master_volume(volume::Int)
        @static if JulGame.WASM_BUILD
            return nothing
        else
        # Convert volume to Int32 and clamp between 0 and 128
        @debug("set_master_volume: Setting master volume to $(volume)")
        volume = Math.TypeConversions.safe_int32_convert(clamp(volume, 0, 128))
        if JGStaticModule.LIB_AVAILABLE
            ccall((:static_set_master_volume, JGStaticModule.LIB_PATH), Int32, (Int32,), Int32(volume))
            return
        end
        SDL2.Mix_MasterVolume(volume)
        return nothing
        end
    end

    function Component.duplicate(this::InternalSoundSource, parent::JulGame.IEntity)
        @debug("duplicate: Duplicating sound from $(this.path), isMusic: $(this.isMusic), channel: $(this.channel), volume: $(this.volume), playOnStart: $(this.playOnStart)")
        newSoundSource = InternalSoundSource(parent, this.path, this.channel, this.volume, this.isMusic, this.playOnStart)
        newSoundSource.isPlaying = this.isPlaying
        return newSoundSource
    end
end
