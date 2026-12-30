debug import std.file : write;
import std.stdio : writeln;
import operations;
import rac.repo;
import rac;
import log;
 
bool isCommand(string arg) {
  return (
    arg == "install" || arg == "delete" || arg == "repo" ||
    arg == "generate" || arg == "listup" || arg == "--root" ||
    arg == "--never-interact" || arg == "update" || arg == "--help" || 
    arg == "--debian" || arg == "--appimage" || arg == "list" ||
    arg == "brake" || arg == "release" || arg == "--cache-dir"
  );
}

int main(string[] args) {
  debug log.warn("This is a development build. Report this at info@redroselinux.org.");

  if (args.length == 1) {
    log.error("Not enough args provided.");
    return 2;
  }

  if (args[1] == "--help") {
    log.info("Car 4.0.2");
    log.info("Authors");
    log.verbose("mostypc123 <mostypc123@redroselinux.org>\n");

    // This part is not only used for the --help command but also it is used for
    // generating markdown user documentation.

    debug string markdownDocs;
    debug markdownDocs ~= (
      "# `car`\n\n" ~

      "Car is the package manager for Redrose Linux. It has been rewritten multiple times " ~
      "and is written in D (historically Nim, C and Python :sob:). It has its own package " ~
      "format `.car.tar.zst` (historically `.tar.zst` and `install_script` :sob:). It can " ~
      "install other package types, too: `.pkg.tar.zst` (Arch Linux), `.deb` (Debian) and " ~
      "AppImage. It is made to be quick. For storing settings and records it uses SQLite3 " ~
      "instead of the old approach (making a new file for everything). The newly released " ~
      "4.0 version can also be used as a Dlang library.\n\n" ~

      "## Argument stacking\n\n" ~
      
      "Car's argument parser lets you stack commands. This can increase speed when you have " ~
      "a lot of operations to run, because the init process of Car's database usually takes " ~
      "about 1-2 milliseconds. \n\nThis is an example of argument stacking: \n\n" ~

      "```bash\n" ~
      "car repo listup delete hello repo package info example install example\n" ~
      "```\n\n"
    );
    
    void command(
      string name, string description, 
      string long_desc = "", string subname = "", 
      string usage = ""
    ) {
      string subname_ = (subname.length == 0 ? "" : " " ~ subname);

      log.info("car" ~ subname_ ~ " \033[1m" ~ name ~ "\033[0m " ~ usage);
      log.verbose(description);

      string full = (subname.length ? subname ~ " " : "") ~ name;

      debug markdownDocs ~= (
        "## `" ~ full ~ "`\n\n" ~
        (usage.length == 0 ? "" : "```bash\ncar " ~ full ~ " " ~ usage ~ "\n```\n\n") ~
        description ~ "\n\n" ~
        (long_desc.length ? long_desc ~ "\n\n" : "")
      );
    }

    command("--never-interact", "Do not use interactive elements");
    command("--root", "Set a different root directory");
    command("--cache-dir", "Set a different cache dir (relative paths use the current directory)");
    
    command("--help", "Show a help message.", "This help message is also used to generate these docs!");

    command(
      "pick", "Pick from Car repositories for initialization.", (
        "Car comes without any repositories set up for you. In this state, you can" ~
        "only install local packages. This command shows some repos you can select " ~
        "for remote packages. \nYou can also use a local file for this, used in the " ~
        "Redrose installer which runs completely offline."
      ), "repo", "(--local <file>)"
    );
    command("add", "Add a repository by URL.", "", "repo", "<url>");
    command("delete", "Remove a repository by URL.", "", "repo", "<url>");
    command(
      "listup", "Update the package list.", (
        "Many people confuse `update` and `listup`. In Redrose words, updating is what " ~
        "Debian calls upgrading. `listup` is the equivalent of `update` in `apt` wording. \n\n" ~
        "While `update` does call `listup`, `repo add` and `delete` don't, and you will " ~
        "have to run this manually. If you regularly run `update`, you don't have to " ~
        "run `listup` regularly and vice versa (that is not very ideal, though)."
      ), "repo"
    );
    command("list", "List all installed repos.", "", "repo");
    command(
      "generate", "Generate a repository from a directory of packages.", (
        "In Car 3.x this used to be the job of `car-repo-init`, however nowadays it " ~ 
        "is done using just Car itself."
      ), "repo", "<dir> <out> <url prefix>"
    );
    command("info", "Show detailed information of a remote package.", "repo package", "", "<package>");
    command("search", "Search for a remote package.", "repo package", "", "<package>");

    command(
      "install", "Install a remote package", (
        "<small>(see also `repo listup` and `repo pick`/`add`)</small>\n\n" ~
        "Unlike Car 3.0, you HAVE to use `--local` for local packages!!"
      ), "", "<package> <package2> ..."
    );
    command(
      "--local", "Install a local package (.car.tar.zst or .pkg.tar.zst)", "",
      "install", "<package> <package2> ..."
    );
    command(
      "--debian", "Install a local Debian package (.deb) - not guaranteed to work", "",
      "install", "<package> <package2> ..."
    );
    command("--appimage", "Install an AppImage - not guaranteed to work", "", "install");
    command("delete", "Delete an installed package by name");

    command(
      "update", "Update the whole system", (
        "As mentioned in `listup`, `update` does not only update the package list, but the " ~ 
        "whole system (of course including the package list). `listup` is for only the pkglist."
      )
    );

    command("brake", "Stop a package from being changed in any way", "", "", "<package>");
    command("release", "Release a package after using the `brake` command", "", "", "<package>");

    debug "CAR_GENERATED_DOCS.md".write(markdownDocs);

    return 0;
  }

  /** 
   * Get an argument by index and exit the program on failure.
   *
   * Params:
   *   index = args index
   */
  string accessArgsMember(size_t index) {
    import core.stdc.stdlib : exit;

    if (index >= args.length) {
      log.error("Not enough args provided.");
      exit(2);
    }

    return args[index];
  }

  string root = "/";
  string cacheDir = "/var/cache/car";
  bool neverInteract = false;
  Operation[] ops;

  size_t i = 1;

  void oneArgBranchHandler(OperationType t) {
    Operation op;
    op.type = t;
    op.selections = [accessArgsMember(i++)];

    ops ~= op;
  }

  void zeroArgBranchHandler(OperationType t, string selection = "") {
    Operation op;
    op.type = t;
    if (selection.length != 0) op.selections = [selection];

    ops ~= op;
  }

  while (i < args.length) {
    string arg = args[i++];

    if (arg == "--never-interact") {
      neverInteract = true;
      continue;
    }

    if (arg == "--root") {
      root = accessArgsMember(i);
      i++;
      continue;
    }

    if (arg == "--cache-dir") {
      cacheDir = accessArgsMember(i);
      i++;
      continue;
    }

    if (arg == "install") {
      Operation op;

      if (i < args.length && args[i] == "--local") {
        op.type = OperationType.InstallLocal;
        i++;
      } else if (i < args.length && args[i] == "--debian") {
        op.type = OperationType.ConvertDebInstall;
        i++;
      } else if (i < args.length && args[i] == "--appimage") {
        op.type = OperationType.InstallAppImage;
        i++;
      } else {
        op.type = OperationType.InstallRemote;
      }

      while (i < args.length) {
        if (args[i] == "--cache-dir") {
          cacheDir = accessArgsMember(i + 1);
          i += 2;
          continue;
        }

        if (isCommand(args[i])) break;
        op.selections ~= args[i++];
      }

      if (op.selections.length == 0) {
        log.error("No packages specified for installation.");
        return 2;
      }

      ops ~= op;
      continue;
    }

    if (arg == "delete") {
      Operation op;
      op.type = OperationType.Delete;

      while (i < args.length && !isCommand(args[i])) {
        op.selections ~= args[i++];
      }

      if (op.selections.length == 0) {
        log.error("No packages specified for deletion.");
        return 2;
      }

      ops ~= op;
      continue;
    }

    if (arg == "repo") {
      string sub = accessArgsMember(i++);

      if (sub == "generate") {
        auto lfuncs = LogFunctions(
          &log.verbose, &log.error,
          &log.info, &log.warn,
          &log.done, &log.ok, &log.ask
        );

        generatePackageList(
          accessArgsMember(i++),
          accessArgsMember(i++),
          accessArgsMember(i++),
          lfuncs
        );
      } else if (sub == "pick") {
        Operation op;
        op.type = OperationType.InitRepos;

        string selection1 = "https://github.com/redroselinux/car3-pkgs/raw/refs/heads/main/repos.json";
        string selection2 = "";

        if (i < args.length && !isCommand(args[i])) {
          selection1 = args[i++];

          if (selection1 == "--local") {
            selection1 = accessArgsMember(i++);
            selection2 = "installer";
          }
        }

        op.selections ~= selection1;
        op.selections ~= selection2;

        ops ~= op;
        continue;
      } else if (sub == "add") {
        oneArgBranchHandler(OperationType.RepoAdd);
        continue;
      } else if (sub == "delete") {
        oneArgBranchHandler(OperationType.RepoRemove);
        continue;
      } else if (sub == "listup") {
        zeroArgBranchHandler(OperationType.Listup);
        continue;
      } else if (sub == "list") {
        zeroArgBranchHandler(OperationType.ListRepos);
        continue;
      } else if (sub == "package") {
        string action = accessArgsMember(i++);

        if (action == "search") {
          oneArgBranchHandler(OperationType.SearchRepoPackages);
        } else if (action == "info") {
          oneArgBranchHandler(OperationType.RepoPackageInfo);
        } else {
          log.error("Invalid arguments");
          return 2;
        }
      } else {
        log.error("Invalid arguments");
        return 2;
      }

      continue;
    }

    if (arg == "update") {
      zeroArgBranchHandler(OperationType.UpdateSys);
      continue;
    } else if (arg == "brake") {
      oneArgBranchHandler(OperationType.Brake);
      continue;
    } else if (arg == "release") {
      oneArgBranchHandler(OperationType.Release);
      continue;
    }

    log.error("Unknown argument: " ~ arg);
    return 2;
  }

  return ops.length > 0 ? runOperations(ops, root, cacheDir, neverInteract) : 0;
}
