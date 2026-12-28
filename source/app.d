import operations;
import std.stdio;
import rac.repo;
import rac;
import log;
 
bool isCommand(string arg) {
  return (
    arg == "install" || arg == "delete" || arg == "repo" ||
    arg == "generate" || arg == "listup" || arg == "--root" ||
    arg == "--never-interact" || arg == "update" || arg == "--help" || 
    arg == "--debian" || arg == "--appimage" || arg == "list"
  );
}

int main(string[] args) {
  if (args.length == 1) {
    log.error("Not enough args provided.");
    return 2;
  }

  if (args[1] == "--help") {
    log.info("Car 4.0");
    log.info("Authors");
    log.verbose("mostypc123 <mostypc123@redroselinux.org>\n");
    
    void command(string name, string description, string subname = "") {
      log.info("car" ~ (subname.length == 0 ? "" : " " ~ subname) ~ " \033[1m" ~ name ~ "\033[0m");
      log.verbose(description);
    }

    command("--help", "Show this help message");

    command("pick", "Pick from Car repositories for initialization", "repo");
    command("add", "Add a repository by URL", "repo");
    command("delete", "Delete a repository by URL", "repo");
    command("listup", "Update the package list", "repo");
    command("list", "List all installed repos", "repo");
    command("generate", "Generate a repository from a directory of packages", "repo");
    command("info", "Show detailed information of a remote package", "repo package");
    command("search", "Search for a remote package", "repo package");

    command("install", "Install a remote package");
    command("--local", "Install a local package (.car.tar.zst or .pkg.tar.zst)", "install");
    command("--debian", "Install a local Debian package (.deb) - not guaranteed to work", "install");
    command("--appimage", "Install an AppImage - not guaranteed to work", "install");
    command("delete", "Delete an installed package by name");

    command("update", "Update the whole system");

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
  bool neverInteract = false;
  Operation[] ops;

  size_t i = 1;

  void oneArgBranchHandler(OperationType t) {
    i++;

    Operation op;
    op.type = t;
    op.selections = [accessArgsMember(i)];
    i++;

    ops ~= op;
  }

  void zeroArgBranchHandler(OperationType t, string selection = "") {
    i++;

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

      while (i < args.length && !isCommand(args[i])) {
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
      if (accessArgsMember(i) == "generate") {
        auto lfuncs = LogFunctions(
          &log.verbose, &log.error,
          &log.info, &log.warn,
          &log.done, &log.ok, &log.ask
        );

        i++;

        generatePackageList(
          accessArgsMember(i++),
          accessArgsMember(i++),
          accessArgsMember(i++),
          lfuncs
        );
      } else if (accessArgsMember(i) == "pick") {
        zeroArgBranchHandler(
          OperationType.InitRepos, 
          "https://github.com/redroselinux/car3-pkgs/raw/refs/heads/main/repos.json"
        );
        continue;
      } else if (accessArgsMember(i) == "add") {
        oneArgBranchHandler(OperationType.RepoAdd);
        continue;
      } else if (accessArgsMember(i) == "delete") {
        oneArgBranchHandler(OperationType.RepoRemove);
        continue;
      } else if (accessArgsMember(i) == "listup") {
        zeroArgBranchHandler(OperationType.Listup);
        continue;
      } else if (accessArgsMember(i) == "list") {
        zeroArgBranchHandler(OperationType.ListRepos);
        continue;
      } else if (accessArgsMember(i) == "package") {
        i++;

        if (accessArgsMember(i) == "search") {
          oneArgBranchHandler(OperationType.SearchRepoPackages);
          continue;
        } else if (accessArgsMember(i) == "info") {
          oneArgBranchHandler(OperationType.RepoPackageInfo);
          continue;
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
    }

    log.error("Unknown argument: " ~ arg);
    return 2;
  }

  return ops.length > 0 ? runOperations(ops, root, neverInteract) : 0;
}
