# Icons by name, from a Linux desktop's icon themes.

file(GLOB sources CONFIGURE_DEPENDS *.swift)

cacao_add_library(CacaoIconTheme ${sources})
