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
    # and released: nearly all of them are on GitHub, which is where their tags
    # are cut, and left an archived copy behind on Codeberg; heks-toon is still
    # developed on Codeberg alone.
    #
    # The input name is the project's own name, never the one it used to have,
    # because the name is also the attribute the package lands on.  WheLK was
    # retired rather than renamed: the bar and the launcher it carried are
    # programs of their own now, balkr and hittir, next to the widget cards
    # (gagn) and the wallpaper (skyla), so the shell itself is gone from here.
    # The other renames, for the reader who arrives with an older lock: dusk is
    # kveld, sill is balkr, flit is hittir, mural is skyla, bibelot is gagn,
    # chime is gna and hasp is loka.
    araneola = { url = "git+https://github.com/jjba23/araneola?ref=refs/tags/v0.2.12"; flake = false; };
    balkr = { url = "git+https://github.com/jjba23/balkr?ref=refs/tags/v0.8.4"; flake = false; };
    bewaking = { url = "git+https://github.com/jjba23/bewaking?ref=refs/tags/v0.5.14"; flake = false; };
    dokgen = { url = "git+https://github.com/jjba23/guile-dokgen?ref=refs/tags/v0.23.2"; flake = false; };
    gagn = { url = "git+https://github.com/jjba23/gagn?ref=refs/tags/v0.5.3"; flake = false; };
    ggg = { url = "git+https://github.com/jjba23/ggg?ref=refs/tags/v2.3.1"; flake = false; };
    gna = { url = "git+https://github.com/jjba23/gna?ref=refs/tags/v0.3.3"; flake = false; };
    heks-toon = { url = "git+https://codeberg.org/jjba23/heks-toon?ref=refs/tags/v0.3.9"; flake = false; };
    hittir = { url = "git+https://github.com/jjba23/hittir?ref=refs/tags/v0.8.0"; flake = false; };
    hygguile = { url = "git+https://github.com/jjba23/hygguile?ref=refs/tags/v2.8.13"; flake = false; };
    iter-vitae = { url = "git+https://github.com/jjba23/iter-vitae?ref=refs/tags/v1.5.9"; flake = false; };
    kracht = { url = "git+https://github.com/jjba23/kracht?ref=refs/tags/v0.4.2"; flake = false; };
    kveld = { url = "git+https://github.com/jjba23/kveld?ref=refs/tags/v0.3.3"; flake = false; };
    lambdock = { url = "git+https://github.com/jjba23/lambdock?ref=refs/tags/v2.3.4"; flake = false; };
    lenkesamler = { url = "git+https://github.com/jjba23/lenkesamler?ref=refs/tags/v0.1.2"; flake = false; };
    loka = { url = "git+https://github.com/jjba23/loka?ref=refs/tags/v0.5.2"; flake = false; };
    maak = { url = "git+https://github.com/jjba23/maak?ref=refs/tags/v1.6.1"; flake = false; };
    mutastructura = { url = "git+https://github.com/jjba23/mutastructura?ref=refs/tags/v0.9.18"; flake = false; };
    olive-css = { url = "git+https://github.com/jjba23/olive-css?ref=refs/tags/v2.0.8"; flake = false; };
    orgwebalchemy = { url = "git+https://github.com/jjba23/orgwebalchemy?ref=refs/tags/v1.3.7"; flake = false; };
    scriba = { url = "git+https://github.com/jjba23/scriba?ref=refs/tags/v1.1.2"; flake = false; };
    sift = { url = "git+https://github.com/jjba23/sift?ref=refs/tags/v1.40.3"; flake = false; };
    skapa = { url = "git+https://github.com/jjba23/skapa?ref=refs/tags/v0.0.22"; flake = false; };
    skyla = { url = "git+https://github.com/jjba23/skyla?ref=refs/tags/v0.4.0"; flake = false; };
    veritas = { url = "git+https://github.com/jjba23/veritas?ref=refs/tags/v1.6.1"; flake = false; };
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
        balkr = { repo = "balkr"; expr = "default.nix"; };
        gagn = { repo = "gagn"; expr = "default.nix"; };
        ggg = { repo = "ggg"; expr = "default.nix"; };
        gna = { repo = "gna"; expr = "default.nix"; };
        guile-bewaking = { repo = "bewaking"; expr = "default.nix"; };
        guile-dokgen = { repo = "dokgen"; expr = "default.nix"; };
        guile-hygguile = { repo = "hygguile"; expr = "default.nix"; };
        guile-kracht = { repo = "kracht"; expr = "default.nix"; };
        guile-olive-css = { repo = "olive-css"; expr = "default.nix"; };
        guile-orgwebalchemy = { repo = "orgwebalchemy"; expr = "default.nix"; };
        guile-scriba = { repo = "scriba"; expr = "default.nix"; };
        guile-veritas = { repo = "veritas"; expr = "default.nix"; };
        heks-toon = { repo = "heks-toon"; expr = "package.nix"; };
        hittir = { repo = "hittir"; expr = "default.nix"; };
        iter-vitae = { repo = "iter-vitae"; expr = "default.nix"; };
        kveld = { repo = "kveld"; expr = "default.nix"; };
        lambdock = { repo = "lambdock"; expr = "package.nix"; };
        lenkesamler = { repo = "lenkesamler"; expr = "default.nix"; };
        loka = { repo = "loka"; expr = "default.nix"; };
        maak = { repo = "maak"; expr = "default.nix"; };
        mutastructura = { repo = "mutastructura"; expr = "default.nix"; };
        sift = { repo = "sift"; expr = "default.nix"; };
        skapa = { repo = "skapa"; expr = "default.nix"; };
        skyla = { repo = "skyla"; expr = "default.nix"; };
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
        "balkr"
        "gagn"
        "ggg"
        "gna"
        "guile-dokgen"
        "heks-toon"
        "hittir"
        "iter-vitae"
        "kveld"
        "lambdock"
        "lenkesamler"
        "loka"
        "maak"
        "mutastructura"
        "sift"
        "skapa"
        "skyla"
      ];

      # nixpkgs hands cargo `--target <triple>', so a Rust build writes its
      # binaries to `target/<triple>/release'.  A project that ships its Scheme
      # tree next to the binary spells the install step out and reads
      # `target/release' there, which is where cargo wrote when no target was
      # named; six of the programs here do exactly that (kveld, balkr, skyla,
      # gagn, gna and hittir), while whelk and the projects that only add a
      # `postInstall' were fine either way.  Rather than restate anyone's install
      # step, make the path they read lead to what cargo wrote: anything under the
      # named target that `target/release' does not have is linked in, by the
      # `preInstall' hook they all call, and only for a derivation whose
      # installPhase reads that path -- a rule about the path, not a list of names
      # to keep in step, and one that does nothing wherever cargo wrote there.
      cargoTargetAlias = final: drv:
        let
          install = drv.installPhase or "";
          target = final.stdenv.hostPlatform.rust.cargoShortTarget;
        in
        if lib.hasInfix "target/release" install
        then drv.overrideAttrs (old: {
          preInstall = ''
            ${old.preInstall or ""}
            if [ -d "target/${target}/release" ]; then
              mkdir -p target/release
              for artifact in "target/${target}/release"/*; do
                if [ -e "$artifact" ] && [ ! -e "target/release/$(basename "$artifact")" ]; then
                  ln -s "../${target}/release/$(basename "$artifact")" target/release/
                fi
              done
            fi
          '';
        })
        else drv;

      # hittir 0.8.0's CLI test compares stderr byte-for-byte after loading a
      # generated settings file.  A clean build tree has no Guile compile cache,
      # so Guile's auto-compilation note is the only thing on that stream; turn
      # it off for the test only, leaving the module to load interpreted.  This
      # can go when hittir's own check phase accounts for a cold cache.
      hittirCheck = drv: drv.overrideAttrs (old: {
        preCheck = ''
          ${old.preCheck or ""}
          export GUILE_AUTO_COMPILE=0
        '';
      });

      # A project's own expression, called against whatever nixpkgs is asking
      # for the package, which is what lets the overlay replace a nixpkgs copy
      # instead of sitting beside it.
      buildProject = final: name:
        let
          source = sources.${name};
          args = lib.mapAttrs (_: dependency: final.${dependency}) (source.args or { });
          project = final.callPackage "${inputs.${source.repo}}/${source.expr}" args;
        in
        cargoTargetAlias final
          (if name == "hittir" then hittirCheck project else project);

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
      # puts exactly one name into `pkgs' rather than all thirty.  The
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
      # evaluate the other twenty-nine, so a project that breaks its own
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
          # each derivation's own meta.platforms, which is how the linux-only
          # ones (every Wayland program here -- lambdock, kveld, balkr, skyla,
          # gagn, gna, hittir and loka, all of which want gtk4) are left out on
          # darwin without a list of names to maintain.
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
            # `meta.mainProgram or name': a project that installs itself under
            # its own name need not say so twice -- kveld, balkr, skyla and gagn
            # leave it out -- while one whose binary differs still names it
            # (guile-dokgen installs `dokgen'), so `programNames' above is the
            # only list that has to be kept in step with the set.
            program = "${drv}/bin/${drv.meta.mainProgram or name}";
            # Nix shows this in `nix run --help' and warns during `nix flake
            # check' when it is missing.
            meta = { description = drv.meta.description or name; };
          })
          (lib.genAttrs programNames (name: pkgs.${name}));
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
