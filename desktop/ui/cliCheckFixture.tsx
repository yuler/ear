import { mount, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import { cliPromptDevSuppressed, refreshCliState, setCliRunner } from "../cliCheck";
import { CURRENT_APP_VERSION } from "../updater";
import { SettingsView } from "../views/SettingsView";
import { CliPrompt } from "./CliPrompt";

/** Mocked process results: `ear --version` prints `version`; `install-cli` relinks it to the app. */
export function CliCheckFixture() {
  cliPromptDevSuppressed.set(false);
  let version: string | null = null;
  const calls = signal<string[]>([]);
  setCliRunner(async (bin, args) => {
    calls.update((c) => [...c, `${bin.split("/").pop()} ${args[0]}`]);
    if (args[0] === "install-cli") {
      version = CURRENT_APP_VERSION;
      return { code: 0, stdout: "" };
    }
    if (version === null) return { code: 127, stdout: "" };
    return { code: 0, stdout: `ear ${version} (schema v1)\n` };
  });
  const launch = (v: string | null) => {
    version = v;
    return refreshCliState();
  };
  return (
    <View>
      <Button onPress={() => void launch(null)}><Text>Launch missing</Text></Button>
      <Button onPress={() => void launch("0.0.1")}><Text>Launch old</Text></Button>
      <Button onPress={() => void launch(CURRENT_APP_VERSION)}><Text>Launch current</Text></Button>
      <Text>{`calls: ${calls().join(", ")}`}</Text>
      <CliPrompt />
      <SettingsView embedded />
    </View>
  );
}

mount(CliCheckFixture);
