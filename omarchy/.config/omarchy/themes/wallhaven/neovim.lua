return {
  {
    "omacom/aether.nvim",
    branch = "v3",
    name = "aether",
    priority = 1000,
    opts = {
      colors = {
        bg = "#0B0924",
        dark_bg = "#08071b",
        darker_bg = "#060512",
        lighter_bg = "#2A1E4A",

        fg = "#FDC1D5",
        dark_fg = "#be91a0",
        light_fg = "#fdcadb",
        bright_fg = "#FFD9E8",
        muted = "#7a6a86",

        red = "#F43974",
        yellow = "#FFC857",
        orange = "#FF9E64",
        green = "#2DD4BF",
        cyan = "#67E8F9",
        blue = "#3C8DE5",
        magenta = "#D937B0",
        brown = "#8A5A6A",

        bright_red = "#FF6B9D",
        bright_yellow = "#FFD98A",
        bright_green = "#5EEAD4",
        bright_cyan = "#A5F3FC",
        bright_blue = "#60A5FA",
        bright_magenta = "#F0A0FA",

        accent = "#c65ce6",
        cursor = "#FFD9E8",
        foreground = "#FDC1D5",
        background = "#0B0924",
        selection = "#2a1f45",
        selection_foreground = "#FFD9E8",
        selection_background = "#2a1f45",
      },
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "aether",
    },
  },
}
