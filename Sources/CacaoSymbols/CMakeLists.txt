# Drawings for system symbol names, as paths in a unit square. No dependencies.

file(GLOB sources CONFIGURE_DEPENDS *.swift)

cacao_add_library(CacaoSymbols ${sources})
