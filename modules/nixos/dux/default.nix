# meta.description = "Dux Modular Shell on top of niri, replacing the wlroots bar and daemons"
{flake, ...}: {lib, ...}: {
  # The shell is its own polkit agent.
  security.soteria.enable = lib.mkForce false;

  # Indexed file search for the launcher.
  programs.dux-search.enable = true;

  home-manager.users.lsanche.imports = [flake.homeModules.dux];
}
