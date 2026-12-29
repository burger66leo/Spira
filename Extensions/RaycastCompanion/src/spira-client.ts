import { execFile } from "node:child_process";
import { mkdtemp, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { isAbsolute, join } from "node:path";

type JSONObject = { [key: string]: unknown };
export type ProfileField = "isEnabled" | "isDialEnabled";
export interface ProfileSummary {
  id: string;
  title: string;
  isEnabled: boolean;
  isDialEnabled: boolean;
}
export interface Snapshot {
  revision: string;
  configuration: JSONObject;
  profiles: ProfileSummary[];
}
export type RunCLI = (args: string[]) => Promise<unknown>;

export class SpiraError extends Error {
  constructor(
    public readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = "SpiraError";
  }
}
function object(value: unknown): value is JSONObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
function malformed(): never {
  throw new SpiraError(
    "invalid_response",
    "The CLI returned an unsupported response. Update Spira and the companion together.",
  );
}
function diagnostic(code: string): SpiraError {
  const messages: Record<string, string> = {
    app_unavailable: "Open the current Spira app build, then refresh.",
    stale_revision:
      "Configuration changed. Refresh and review it before trying again.",
    request_timeout:
      "Spira did not reply. Refresh to check the result before trying again.",
    configuration_unavailable:
      "Resolve the configuration load error in Spira, then refresh.",
    request_expired: "The request expired. Refresh before trying again.",
  };
  // Never show CLI-provided message/path: they can include local action data.
  return new SpiraError(
    code,
    messages[code] ??
      "Spira rejected this request. Check the configuration in Spira.",
  );
}
export function parseEnvelope(value: unknown): JSONObject {
  if (!object(value) || typeof value.ok !== "boolean") malformed();
  if (!value.ok) {
    if (
      !Array.isArray(value.diagnostics) ||
      !object(value.diagnostics[0]) ||
      typeof value.diagnostics[0].code !== "string"
    )
      malformed();
    throw diagnostic(value.diagnostics[0].code);
  }
  return value;
}
export function parseSnapshot(value: unknown): Snapshot {
  const envelope = parseEnvelope(value);
  const config = envelope.configuration;
  if (
    typeof envelope.revision !== "string" ||
    !envelope.revision ||
    !object(config) ||
    !Array.isArray(config.profiles)
  )
    malformed();
  const ids = new Set<string>();
  const profiles = config.profiles.map((profile): ProfileSummary => {
    if (
      !object(profile) ||
      typeof profile.id !== "string" ||
      !profile.id ||
      ids.has(profile.id) ||
      typeof profile.isEnabled !== "boolean" ||
      (profile.isDialEnabled !== undefined &&
        typeof profile.isDialEnabled !== "boolean")
    )
      malformed();
    ids.add(profile.id);
    let title = profile.id;
    const identity = profile.identity;
    if (object(identity)) {
      if (object(identity.allApplications)) title = "All Applications";
      else if (
        object(identity.application) &&
        typeof identity.application.bundleIdentifier === "string"
      )
        title = identity.application.bundleIdentifier;
    }
    return {
      id: profile.id,
      title,
      isEnabled: profile.isEnabled,
      isDialEnabled: profile.isDialEnabled ?? true,
    };
  });
  return { revision: envelope.revision, configuration: config, profiles };
}

/** No shell is involved; only the configured executable receives argument arrays. */
export function cliRunner(binary: string): RunCLI {
  if (!isAbsolute(binary))
    throw new SpiraError(
      "cli_path_invalid",
      "Set an absolute Spira CLI path in extension preferences.",
    );
  return (args) =>
    new Promise((resolve, reject) => {
      execFile(
        binary,
        args,
        {
          timeout: 15_000,
          maxBuffer: 3_000_000,
          encoding: "utf8",
          windowsHide: true,
        },
        (error, stdout) => {
          // Parse structured rejection even when CLI exits nonzero. Do not log stdout/stderr.
          let parsed: unknown;
          try {
            parsed = JSON.parse(stdout);
          } catch {
            if (error && "code" in error && error.code === "ENOENT")
              reject(
                new SpiraError(
                  "cli_missing",
                  "The CLI executable was not found. Check extension preferences.",
                ),
              );
            else if (error && "code" in error && error.code === "EACCES")
              reject(
                new SpiraError(
                  "cli_not_executable",
                  "The configured CLI is not executable.",
                ),
              );
            else if (error)
              reject(
                new SpiraError(
                  "cli_process_failed",
                  "The CLI failed or timed out. Refresh before retrying any change.",
                ),
              );
            else
              reject(
                new SpiraError(
                  "invalid_response",
                  "The CLI did not return JSON. Use the current built spira executable.",
                ),
              );
            return;
          }
          try {
            parseEnvelope(parsed);
            if (error)
              throw new SpiraError(
                "cli_process_failed",
                "The CLI exited unsuccessfully. Refresh before retrying any change.",
              );
            resolve(parsed);
          } catch (reason) {
            reject(reason);
          }
        },
      );
    });
}

export async function readProfiles(run: RunCLI): Promise<Snapshot> {
  return parseSnapshot(await run(["config", "read", "--json"]));
}

/** Read-modify-diff-apply with compare-and-swap. Never retry a mutation automatically. */
export async function setProfileEnabled(
  run: RunCLI,
  id: string,
  field: ProfileField,
  enabled: boolean,
): Promise<void> {
  const snapshot = await readProfiles(run);
  const profile = snapshot.profiles.find((item) => item.id === id);
  if (!profile)
    throw new SpiraError(
      "profile_missing",
      "This profile no longer exists. Refresh the list.",
    );
  if (profile[field] === enabled) return;
  const candidate = structuredClone(snapshot.configuration);
  const records = candidate.profiles as JSONObject[];
  const index = records.findIndex((item) => item.id === id);
  records[index][field] = enabled;
  const directory = await mkdtemp(join(tmpdir(), "spira-companion-"));
  try {
    const file = join(directory, "candidate.json");
    await writeFile(file, JSON.stringify(candidate), {
      mode: 0o600,
      flag: "wx",
    });
    const diff = parseEnvelope(await run(["config", "diff", file, "--json"]));
    if (diff.revision !== snapshot.revision) throw diagnostic("stale_revision");
    if (
      !Array.isArray(diff.changedPaths) ||
      diff.changedPaths.some((path) => typeof path !== "string")
    )
      malformed();
    // Ensure the native validator has not introduced any unrelated semantic changes.
    if (
      diff.changedPaths.length !== 1 ||
      diff.changedPaths[0] !== `/profiles/${index}/${field}`
    ) {
      throw new SpiraError(
        "unexpected_diff",
        "Spira reported additional changes. Review the configuration in Spira before applying.",
      );
    }
    const applied = parseEnvelope(
      await run([
        "config",
        "apply",
        file,
        "--expected-revision",
        snapshot.revision,
        "--json",
      ]),
    );
    if (typeof applied.revision !== "string" || !applied.revision) malformed();
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
}
