module CoroutineModule
    using ..JulGame

    export Coroutine
    mutable struct Coroutine
        condition::Condition
        task::Task

        function Coroutine(condition::Union{Condition, Nothing} = nothing)
            this = new()

            if condition !== nothing
                this.condition = condition
            end

            return this
        end
    end

    function start_coroutine(this::Coroutine, func, params...)
        if JulGame.is_wasm_target()
            func(params...)
            return this
        end
        this.task = @task func(params...)
        schedule(this.task)

        push!(JulGame.Coroutines, this)
        this.condition = isdefined(this, :condition) ? Condition() : JulGame.main_loop().coroutine_condition

        return this
    end

    function start_coroutine(func, params...)
        if JulGame.is_wasm_target()
            func(params...)
            return Coroutine(nothing)
        end
        this = Coroutine(JulGame.main_loop().coroutine_condition)
        this.task = @task func(params...)
        schedule(this.task)

        push!(JulGame.Coroutines, this)

        return this
    end

    function wait_for_coroutine(this::Coroutine)
        JulGame.is_wasm_target() && return nothing
        wait(this.condition)
    end

    function wait_for_coroutine()
        JulGame.is_wasm_target() && return nothing
        wait(JulGame.main_loop().coroutine_condition)
    end
end
