module JulGameEditor
    __precompile__(false)

    include("../Editor.jl")
    
    function run()
       Editor.run()
    end

    julia_main() = run()
end