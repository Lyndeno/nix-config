{pkgs, ...}: {
  stylix = {
    polarity = "dark";
    cursor = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
      size = 24;
    };
    opacity = {
      terminal = 0.85;
      popups = 0.85;
      desktop = 0.85;
    };
    fonts = let
      cascadia = pkgs.nerd-fonts.caskaydia-cove;
    in {
      serif = {
        package = pkgs.sf-pro-display-nerd;
        name = pkgs.sf-pro-display-nerd.fontFamily;
      };
      sansSerif = {
        package = pkgs.sf-pro-display-nerd;
        name = pkgs.sf-pro-display-nerd.fontFamily;
      };
      monospace = {
        package = cascadia;
        name = "CaskaydiaCove Nerd Font Mono";
      };
      sizes = {
        desktop = 11;
        popups = 12;
      };
    };
  };
}
