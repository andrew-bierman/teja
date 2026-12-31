#!/usr/bin/osascript -l JavaScript
// Merge Teja's desired Tinycast custom commands into the UserDefaults domain
// (com.abueammar.tinycast by default), preserving everything else.
//
// Usage: osascript -l JavaScript sync.js <desired.json> [domain] [backupDir] [enable]
//   desired.json: JSON array of {id, name, command} (id = Teja-managed UUID).
//   domain: defaults to $TEJA_TINYCAST_DOMAIN or com.abueammar.tinycast.
//   backupDir: defaults to ~/Library/Application Support/Teja.
//   enable: "1" also sets customCommandsEnabled (used by `teja tinycast on`).
// Prints "changed" or "unchanged" to stdout. Aborts without writing if the
// stored value is not NSData containing a JSON array or if backup fails.
// Never touches entries that are not Teja-managed (UUID prefix
// 00000000-0000-4000-8000-) or strict Raycast imports of Teja scripts.
// JXA, not hs.json: hs.json can turn [] into {}, which Tinycast decodes as
// an empty library.

const MANAGED_PREFIX = "00000000-0000-4000-8000-";
const OLD_IMPORT_RE = /^(?:\/usr\/bin\/env\s+(?:sh|bash|zsh)|\/bin\/(?:sh|bash|zsh))\s+(?:'[^']*\/integrations\/tinycast\/[a-z0-9-]+\.sh'|"[^"]*\/integrations\/tinycast\/[a-z0-9-]+\.sh"|[^\s'"]*\/integrations\/tinycast\/[a-z0-9-]+\.sh)(?:\s+"\$@")?\s*$/;

function writeStdout(line) {
  const data = $.NSString.stringWithString(line + "\n")["dataUsingEncoding:"]($.NSUTF8StringEncoding);
  $.NSFileHandle.fileHandleWithStandardOutput["writeData:"](data);
}

function canonicalStringify(value) {
  if (Array.isArray(value)) {
    return "[" + value.map(canonicalStringify).join(",") + "]";
  }
  if (value !== null && typeof value === "object") {
    const keys = Object.keys(value).sort();
    return "{" + keys.map((k) => JSON.stringify(k) + ":" + canonicalStringify(value[k])).join(",") + "}";
  }
  return JSON.stringify(value);
}

function arg(index) {
  // arguments[0..3] are osascript, -l, JavaScript, <script>; user args start at 4.
  const args = $.NSProcessInfo.processInfo.arguments;
  const i = index + 3;
  return i < args.count ? ObjC.unwrap(args.objectAtIndex(i)) : undefined;
}

function main() {
  const desiredPath = arg(1);
  const domain = arg(2) || $.NSProcessInfo.processInfo.environment.objectForKey("TEJA_TINYCAST_DOMAIN") || "com.abueammar.tinycast";
  const backupDir = arg(3) || $.NSProcessInfo.processInfo.environment.objectForKey("TEJA_TINYCAST_BACKUP_DIR") || $.NSProcessInfo.processInfo.environment.objectForKey("HOME") + "/Library/Application Support/Teja";
  const enable = arg(4) === "1";

  const desiredText = $.NSString["stringWithContentsOfFile:encoding:error:"](desiredPath, $.NSUTF8StringEncoding, null);
  if (!desiredText) throw new Error("Cannot read desired commands: " + desiredPath);
  const desired = JSON.parse(ObjC.unwrap(desiredText));
  if (!Array.isArray(desired)) throw new Error("Desired commands must be a JSON array");

  const defaults = $.NSUserDefaults.alloc["initWithSuiteName:"](domain);
  const raw = defaults["objectForKey:"]("customCommands");
  let existing = [];
  let rawText = null;
  if (raw !== undefined && raw !== null) {
    if (!raw["isKindOfClass:"]($.NSData.class)) {
      throw new Error("Stored customCommands is not Data; aborting without writing");
    }
    const text = ObjC.unwrap($.NSString.alloc["initWithData:encoding:"](raw, $.NSUTF8StringEncoding));
    if (text === undefined || text === null) throw new Error("Stored customCommands is not UTF-8 data");
    existing = JSON.parse(text);
    if (!Array.isArray(existing)) throw new Error("Stored customCommands is not a JSON array; aborting without writing");
    rawText = text;
  }

  const desiredById = {};
  for (const entry of desired) {
    if (entry && typeof entry.id === "string" && typeof entry.name === "string" && typeof entry.command === "string") {
      desiredById[entry.id] = entry;
    }
  }

  const isManaged = (entry) => typeof entry.id === "string" && entry.id.indexOf(MANAGED_PREFIX) === 0;
  const isOldImport = (entry) => desired.length > 0 && typeof entry.command === "string" && OLD_IMPORT_RE.test(entry.command);

  const result = [];
  const seen = {};
  for (const entry of existing) {
    if (isManaged(entry)) {
      const fresh = desiredById[entry.id];
      if (!fresh) continue; // action no longer exists
      // Keep the user's isEnabled/showsInRootSearch/iconSymbol and unknown fields.
      result.push(Object.assign({}, entry, {name: fresh.name, command: fresh.command}));
      seen[entry.id] = true;
    } else if (!isOldImport(entry)) {
      result.push(entry);
    }
  }
  for (const entry of desired) {
    if (seen[entry.id]) continue;
    result.push({
      id: entry.id, name: entry.name, command: entry.command,
      isEnabled: true, showsInRootSearch: true, loadsShellEnvironment: false,
      requiresConfirmation: false, showsConfirmation: false, arguments: [],
      showsOutput: false, workingDirectory: null, iconSymbol: null,
    });
  }

  if (canonicalStringify(result) === canonicalStringify(existing)) {
    if (enable && !defaults["boolForKey:"]("customCommandsEnabled")) {
      defaults["setBool:forKey:"](true, "customCommandsEnabled");
    }
    writeStdout("unchanged");
    return;
  }
  // Back up the previous value only when modifying, and abort if backup fails.
  if (rawText !== null) {
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    const backup = backupDir + "/tinycast-customCommands-" + stamp + ".json";
    $.NSFileManager.defaultManager["createDirectoryAtPath:withIntermediateDirectories:attributes:error:"](backupDir, true, undefined, undefined);
    const ok = $.NSString.stringWithString(rawText)["writeToFile:atomically:encoding:error:"](backup, true, $.NSUTF8StringEncoding, undefined);
    if (!ok) throw new Error("Failed to back up customCommands to " + backup + "; aborting without writing");
  }
  const encoded = JSON.stringify(result);
  const data = $.NSString.stringWithString(encoded)["dataUsingEncoding:"]($.NSUTF8StringEncoding);
  defaults["setObject:forKey:"](data, "customCommands");
  if (enable) defaults["setBool:forKey:"](true, "customCommandsEnabled");
  writeStdout("changed");
}

main();
