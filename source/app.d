import operations;
import std.stdio;
import rac.repo;
import rac;
import log;
 
bool isCommand(string arg) {
  return (
    arg == "install" || arg == "delete" || arg == "repo" ||
    arg == "generate" || arg == "listup" || arg == "--root" ||
    arg == "--never-interact" || arg == "update" || 
    arg == "--debian" || arg == "--appimage" || arg == "list"
  );
}

int main(string[] args) {
  if (args.length == 1) {
    log.error("Not enough args provided.");
    return 2;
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
        i++;

        Operation op;
        op.type = OperationType.InitRepos;

        // TODO: settable url
        op.selections ~= "https://github.com/redroselinux/car3-pkgs/raw/refs/heads/main/repos.json";

        ops ~= op;
        continue;
      } else if (accessArgsMember(i) == "add") {
        i++;

        Operation op;
        op.type = OperationType.RepoAdd;
        op.selections = [accessArgsMember(i)];
        i++;

        ops ~= op;
        continue;
      } else if (accessArgsMember(i) == "delete") {
        i++;

        Operation op;
        op.type = OperationType.RepoRemove;
        op.selections = [accessArgsMember(i)];
        i++;

        ops ~= op;
        continue;
      } else if (accessArgsMember(i) == "listup") {
        i++;

        Operation op;
        op.type = OperationType.Listup;

        ops ~= op;
        continue;
      } else if (accessArgsMember(i) == "list") {
        i++;

        Operation op;
        op.type = OperationType.ListRepos;

        ops ~= op;
        continue;
      } else if (accessArgsMember(i) == "package") {
        i++;

        if (accessArgsMember(i) == "search") {
          i++;

          Operation op;
          op.type = OperationType.SearchRepoPackages;
          op.selections = [accessArgsMember(i)];
          i++;

          ops ~= op;
          continue;
        } else if (accessArgsMember(i) == "info") {
          i++;

          Operation op;
          op.type = OperationType.RepoPackageInfo;
          op.selections = [accessArgsMember(i)];
          i++;

          ops ~= op;
          continue;
        }
      } else {
        log.error("Invalid arguments");
        return 2;
      }

      continue;
    }

    if (arg == "update") {
      Operation op;
      op.type = OperationType.UpdateSys;
      ops ~= op;
      continue;
    }

    log.error("Unknown argument: " ~ arg);
    return 2;
  }

  return ops.length > 0 ? runOperations(ops, root, neverInteract) : 0;
}
