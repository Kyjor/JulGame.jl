module JulGameEditor
    # The editor includes several files twice. Julia refuses to precompile a module that overwrites methods.
    __precompile__(false)

    include("../Editor.jl")
    
    function run()
       Editor.run()
    end

    julia_main() = run()
end