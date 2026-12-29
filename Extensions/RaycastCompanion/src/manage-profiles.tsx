import {
  Action,
  ActionPanel,
  Icon,
  List,
  Keyboard,
  Toast,
  getPreferenceValues,
  openExtensionPreferences,
  showToast,
} from "@raycast/api";
import { useCallback, useEffect, useRef, useState } from "react";
import {
  ProfileField,
  ProfileSummary,
  SpiraError,
  cliRunner,
  readProfiles,
  setProfileEnabled,
} from "./spira-client";

export default function Command() {
  const { cliPath } = getPreferenceValues<{ cliPath: string }>();
  const [profiles, setProfiles] = useState<ProfileSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [connected, setConnected] = useState(false);
  const [error, setError] = useState<string>();
  const busy = useRef(false);
  const refresh = useCallback(async () => {
    if (busy.current) return;
    busy.current = true;
    setLoading(true);
    setConnected(false);
    try {
      const snapshot = await readProfiles(cliRunner(cliPath));
      setProfiles(snapshot.profiles);
      setConnected(true);
      setError(undefined);
    } catch (reason) {
      setProfiles([]);
      setError(
        reason instanceof SpiraError
          ? reason.message
          : "Unable to read Spira. Check your CLI path and refresh.",
      );
    } finally {
      busy.current = false;
      setLoading(false);
    }
  }, [cliPath]);
  useEffect(() => {
    void refresh();
  }, [refresh]);

  async function toggle(profile: ProfileSummary, field: ProfileField) {
    if (busy.current || !connected) return;
    busy.current = true;
    setLoading(true);
    const toast = await showToast({
      style: Toast.Style.Animated,
      title: "Updating Spira",
    });
    try {
      await setProfileEnabled(
        cliRunner(cliPath),
        profile.id,
        field,
        !profile[field],
      );
      toast.style = Toast.Style.Success;
      toast.title = "Spira Updated";
    } catch (reason) {
      toast.style = Toast.Style.Failure;
      toast.title = "Update Not Confirmed";
      toast.message =
        reason instanceof SpiraError
          ? reason.message
          : "Refresh before trying again.";
    } finally {
      busy.current = false;
      await refresh();
    }
  }
  const commonActions = (
    <>
      <Action
        title="Refresh Connection"
        icon={Icon.ArrowClockwise}
        onAction={refresh}
        shortcut={Keyboard.Shortcut.Common.Refresh}
      />
      <Action
        title="Configure CLI Path"
        icon={Icon.Gear}
        onAction={openExtensionPreferences}
      />
    </>
  );
  return (
    <List isLoading={loading} searchBarPlaceholder="Search Spira profiles">
      <List.Section title="Connection">
        <List.Item
          title={
            loading
              ? "Checking Spira"
              : connected
                ? "Spira Responded"
                : "Spira Unavailable"
          }
          icon={connected ? Icon.CheckCircle : Icon.ExclamationMark}
          subtitle={
            error ??
            (connected
              ? "Validated by the latest CLI read; refresh to check again"
              : "Requires the current Spira app build to be running")
          }
          actions={<ActionPanel>{commonActions}</ActionPanel>}
        />
      </List.Section>
      <List.Section
        title="Profiles"
        subtitle="Profiles follow the foreground app; enablement does not select an active profile"
      >
        {profiles.map((profile) => (
          <List.Item
            key={profile.id}
            title={profile.title}
            subtitle={profile.id}
            icon={Icon.AppWindow}
            accessories={[
              { text: profile.isEnabled ? "Profile On" : "Profile Off" },
              { text: profile.isDialEnabled ? "Dial On" : "Dial Off" },
            ]}
            actions={
              <ActionPanel>
                <Action
                  title={
                    profile.isEnabled ? "Disable Profile" : "Enable Profile"
                  }
                  icon={Icon.Switch}
                  onAction={() => toggle(profile, "isEnabled")}
                />
                <Action
                  title={profile.isDialEnabled ? "Disable Dial" : "Enable Dial"}
                  icon={Icon.Circle}
                  onAction={() => toggle(profile, "isDialEnabled")}
                />
                {commonActions}
              </ActionPanel>
            }
          />
        ))}
      </List.Section>
    </List>
  );
}
