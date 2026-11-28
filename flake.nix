# nix-jointhefreeworld

# Copyright © Josep Bigorra <jjbigorra@gmail.com>

# nix-jointhefreeworld is free software, released under the MIT license: you
# may use, copy, modify, merge, publish, distribute, sublicense and sell it,
# provided that the copyright notice and this permission notice are included in
# all copies or substantial portions of it; see LICENSE.

# nix-jointhefreeworld is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
# FITNESS FOR A PARTICULAR PURPOSE.  In no event shall the authors or copyright
# holders be liable for any claim, damages or other liability arising from it.

{
  description = "Jointhefreeworld's Nix package set: programs, Guile libraries, Emacs packages, and the packages nixpkgs is missing";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # The two halves are flakes of their own, so either can be taken without the
    # other: `...?dir=emacs' brings five small repositories and no Guile
    # dependency at all, `...?dir=guile-deps' brings only the dependencies.  This
    # flake follows both and puts them back together, and `follows' keeps the
    # three of them on one nixpkgs rather than one each.
    guile-deps = { url = "path:./guile-deps"; inputs.nixpkgs.follows = "nixpkgs"; };
    emacs = { url = "path:./emacs"; inputs.nixpkgs.follows = "nixpkgs"; };

    # One input per project, pinned by flake.lock.  `flake = false' because only
    # the source tree is wanted: each package is built with that project's own
    # expression, so this file never restates how something is built and the
    # two cannot drift apart.  The URL follows wherever a project is developed
    # and released: most of them moved to GitHub, and left an archived copy
    # behind on Codeberg; heks-toon is still developed on Codeberg alone.
    araneola = { url = "git+https://github.com/jjba23/araneola?ref=refs/tags/v0.2.11"; flake = false; };
    bewaking = { url = "git+https://github.com/jjba23/bewaking?ref=refs/tags/v0.5.12"; flake = false; };
    bibelot = { url = "git+https://github.com/jjba23/bibelot?ref=refs/tags/v0.1.0"; flake = false; };
    chime = { url = "git+https://github.com/jjba23/chime?ref=refs/tags/v0.1.0"; flake = false; };
    dusk = { url = "git+https://github.com/jjba23/dusk?ref=refs/tags/v0.1.0"; flake = false; };
    dokgen = { url = "git+https://github.com/jjba23/guile-dokgen?ref=refs/tags/v0.12.0"; flake = false; };
    ggg = { url = "git+https://github.com/jjba23/ggg?ref=refs/tags/v2.1.5"; flake = false; };
    hasp = { url = "git+https://github.com/jjba23/hasp?ref=refs/tags/v0.1.1"; flake = false; };
    heks-toon = { url = "git+https://codeberg.org/jjba23/heks-toon?ref=refs/tags/v0.3.9"; flake = false; };
    hygguile = { url = "git+https://github.com/jjba23/hygguile?ref=refs/tags/v2.8.11"; flake = false; };
    iter-vitae = { url = "git+https://github.com/jjba23/iter-vitae?ref=refs/tags/v1.5.7"; flake = false; };
    kracht = { url = "git+https://github.com/jjba23/kracht?ref=refs/tags/v0.4.0"; flake = false; };
    lambdock = { url = "git+https://github.com/jjba23/lambdock?ref=refs/tags/v2.3.2"; flake = false; };
    lenkesamler = { url = "git+https://github.com/jjba23/lenkesamler?ref=refs/tags/v0.1.0"; flake = false; };
    maak = { url = "git+https://github.com/jjba23/maak?ref=refs/tags/v1.6.0"; flake = false; };
    mural = { url = "git+https://github.com/jjba23/mural?ref=refs/tags/v0.1.0"; flake = false; };
    mutastructura = { url = "git+https://github.com/jjba23/mutastructura?ref=refs/tags/v0.9.16"; flake = false; };
    olive-css = { url = "git+https://github.com/jjba23/olive-css?ref=refs/tags/v2.0.5"; flake = false; };
    orgwebalchemy = { url = "git+https://github.com/jjba23/orgwebalchemy?ref=refs/tags/v1.3.5"; flake = false; };
    scriba = { url = "git+https://github.com/jjba23/scriba?ref=refs/tags/v1.1.2"; flake = false; };
    sift = { url = "git+https://github.com/jjba23/sift?ref=refs/tags/v1.39.6"; flake = false; };
    skapa = { url = "git+https://github.com/jjba23/skapa?ref=refs/tags/v0.0.21"; flake = false; };
    veritas = { url = "git+https://github.com/jjba23/veritas?ref=refs/tags/v1.6.0"; flake = false; };
    whelk = { url = "git+https://github.com/jjba23/whelk?ref=refs/tags/v0.56.0"; flake = false; };
    whelk-bar = { url = "git+https://github.com/jjba23/whelk-bar?ref=refs/tags/v0.2.0"; flake = false; };
    whelk-launcher = { url = "git+https://github.com/jjba23/whelk-launcher?ref=refs/tags/v0.1.0"; flake = false; };
  };

  outputs = { self, nixpkgs, guile-deps, emacs, ... }@inputs:
    let
      inherit (nixpkgs) lib;

      # x86_64-darwin is gone on purpose: nixpkgs 26.11 dropped it, so listing
      # it here would make evaluation fail for every consumer of the set.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      forAllSystems = lib.genAttrs systems;

      # Attribute name -> the input it comes from, and the expression to call
      # inside it.  The names are the ones nixpkgs uses (`guile-veritas'), so
      # that the overlay replaces an older nixpkgs copy in place rather than
      # adding a second package under a different name.
      sources = {
        araneola = { repo = "araneola"; expr = "default.nix"; };
        bibelot = { repo = "bibelot"; expr = "default.nix"; };
        chime = { repo = "chime"; expr = "default.nix"; };
        dusk = { repo = "dusk"; expr = "default.nix"; };
        ggg = { repo = "ggg"; expr = "default.nix"; };
        guile-bewaking = { repo = "bewaking"; expr = "default.nix"; };
        guile-dokgen = { repo = "dokgen"; expr = "default.nix"; };
        guile-hygguile = { repo = "hygguile"; expr = "default.nix"; };
        guile-kracht = { repo = "kracht"; expr = "default.nix"; };
        guile-olive-css = { repo = "olive-css"; expr = "default.nix"; };
        guile-orgwebalchemy = { repo = "orgwebalchemy"; expr = "default.nix"; };
        guile-scriba = { repo = "scriba"; expr = "default.nix"; };
        guile-veritas = { repo = "veritas"; expr = "default.nix"; };
        hasp = { repo = "hasp"; expr = "default.nix"; };
        heks-toon = { repo = "heks-toon"; expr = "package.nix"; };
        iter-vitae = { repo = "iter-vitae"; expr = "default.nix"; };
        lambdock = { repo = "lambdock"; expr = "package.nix"; };
        lenkesamler = { repo = "lenkesamler"; expr = "default.nix"; };
        maak = { repo = "maak"; expr = "default.nix"; };
        mural = { repo = "mural"; expr = "default.nix"; };
        mutastructura = { repo = "mutastructura"; expr = "default.nix"; };
        sift = { repo = "sift"; expr = "default.nix"; };
        skapa = { repo = "skapa"; expr = "default.nix"; };
        whelk = { repo = "whelk"; expr = "default.nix"; args = { hasp = "hasp"; }; };
        whelk-bar = { repo = "whelk-bar"; expr = "default.nix"; };
        whelk-launcher = { repo = "whelk-launcher"; expr = "default.nix"; };
      };

      # The names the other two flakes own, so that this one can list their
      # packages next to its own without restating how to build them.
      depNames = [
        "guile-uuid"
        "guile-dbi"
        "guile-dbd-sqlite3"
        "guile-dbd-mysql"
        "guile-dbd-postgresql"
      ];

      elispNames = [
        "maak"
        "veritas"
        "modusregel"
        "tekengrootte"
        "welkomscherm"
      ];

      # The packages that install a program.  A list of names rather than a
      # filter over every derivation: `apps' should not have to force the whole
      # set to find out which ones have a `meta.mainProgram'.
      programNames = [
        "araneola"
        "chime"
        "dusk"
        "guile-dokgen"
        "ggg"
        "hasp"
        "heks-toon"
        "iter-vitae"
        "lambdock"
        "lenkesamler"
        "maak"
        "mural"
        "mutastructura"
        "sift"
        "skapa"
        "whelk"
      ];

      # A project's own expression, called against whatever nixpkgs is asking
      # for the package, which is what lets the overlay replace a nixpkgs copy
      # instead of sitting beside it.
      buildProject = final: name:
        let
          source = sources.${name};
          args = lib.mapAttrs (_: dependency: final.${dependency}) (source.args or { });
        in
        final.callPackage "${inputs.${source.repo}}/${source.expr}" args;

      # Everything this flake adds to nixpkgs: the dependencies, through the
      # guile-deps flake's overlay so their expression has exactly one home, and
      # the projects.  `final.callPackage' is what lets one of them need another
      # — araneola needs guile-scriba, and here it gets this set's scriba.  The
      # dependencies overlay only reads `final', hence the same value twice.
      packageSet = final:
        (guile-deps.overlays.default final final)
        // (lib.mapAttrs (name: _: buildProject final name) sources);

      packagesOverlay = final: prev: packageSet final;

      overlay = final: prev:
        (packagesOverlay final prev)
        // {
          # The scope Emacs packages live in, extended in place, so that
          # `pkgs.emacsPackages.maak' and `pkgs.emacsPackages.withPackages'
          # both see the five of the emacs flake.  `prev' and not `final': the
          # scope is being defined in terms of itself here, which would not
          # terminate.
          emacsPackages = prev.emacsPackages.overrideScope emacs.overlays.default;
        };

      # Nothing shadows anything here: one attribute, and every package under it
      # — `pkgs.jointhefreeworld.maak'.  The packages are built against a pkgs
      # that has the names, so one that needs a sibling still finds it.
      namespacedOverlay = final: prev:
        let pkgs = final.extend packagesOverlay;
        in { jointhefreeworld = packageSet pkgs; };

      # One overlay per package, so that `nixpkgs.overlays = [ ...overlays.maak ]'
      # puts exactly one name into `pkgs' rather than all twenty-one.  The
      # dependencies are the guile-deps flake's own per-package overlays,
      # re-exported so that there is one way to ask for one of them.
      perPackageOverlays =
        lib.mapAttrs
          (name: _: (final: prev:
            let pkgs = final.extend packagesOverlay;
            in { ${name} = pkgs.${name}; }))
          sources
        // (builtins.removeAttrs guile-deps.overlays [ "default" ]);

      # Values here are lazy on purpose: asking for one package must not
      # evaluate the other twenty-one, so a project that breaks its own
      # expression takes down itself and nothing else.  `checks' below is where
      # the set is forced, because that is a check's job.
      packagesFor = system:
        let pkgs = nixpkgs.legacyPackages.${system}.extend overlay;
        in
        (lib.mapAttrs (name: _: pkgs.${name}) sources)
        // (lib.genAttrs depNames (name: pkgs.${name}))
        // (lib.listToAttrs
          (map (name: lib.nameValuePair "emacs-${name}" pkgs.emacsPackages.${name}) elispNames));

      checksFor = system:
        let
          pkgs = nixpkgs.legacyPackages.${system}.extend overlay;
          # Here, and only here, every package is forced: `availableOn' reads
          # each derivation's own meta.platforms, which is how a linux-only
          # package (lambdock wants wayland and gtk4) is left out on darwin
          # without a list of names to maintain.
          available = lib.filterAttrs
            (_: drv: lib.meta.availableOn pkgs.stdenv.hostPlatform drv)
            self.packages.${system};
        in
        available // emacs.checks.${system};

      appsFor = system:
        let pkgs = nixpkgs.legacyPackages.${system}.extend overlay;
        in
        lib.mapAttrs'
          (name: drv: lib.nameValuePair name {
            type = "app";
            program = "${drv}/bin/${drv.meta.mainProgram}";
            # Nix shows this in `nix run --help' and warns during `nix flake
            # check' when it is missing.
            meta = { description = drv.meta.description or name; };
          })
          (lib.filterAttrs
            (_: drv: drv.meta ? mainProgram)
            (lib.genAttrs programNames (name: pkgs.${name})));
    in
    {
      overlays = perPackageOverlays // {
        default = overlay;
        namespaced = namespacedOverlay;
      };

      # Not under `overlays', because it is not an overlay for `pkgs': it is an
      # overlay for the Emacs package scope.  Apply it with
      # `pkgs.emacsPackages.overrideScope nix-jointhefreeworld.emacsOverlay'.
      emacsOverlay = emacs.overlays.default;

      packages = forAllSystems packagesFor;

      # `nix flake check' builds the whole set and runs every Emacs test suite;
      # that is what CI runs.
      checks = forAllSystems checksFor;

      apps = forAllSystems appsFor;
    };
}
