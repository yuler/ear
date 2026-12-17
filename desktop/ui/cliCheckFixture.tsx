import { mount, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import { cliPromptDevSuppressed, EXPECTED_CLI_PROTOCOL, refreshCliState, setCliRunner } from "../cliCheck";
import { CURRENT_APP_VERSION } from "../updater";
import { SettingsView } from "../views/SettingsView";
import { CliPrompt } from "./CliPrompt";

/** Mocked process results: `ear --version` prints `versionOutput`; `install-cli` relinks it to the app. */
export function CliCheckFixture() {
  cliPromptDevSuppressed.set(false);
  let versionOutput: string | null = null;
  const calls = signal<string[]>([]);
  setCliRunner(async (bin, args) => {
    calls.update((c) => [...c, `${bin.split("/").pop()} ${args[0]}`]);
    if (args[0] === "install-cli") {
      versionOutput = `ear ${CURRENT_APP_VERSION} (bundled; protocol ${EXPECTED_CLI_PROTOCOL})\n`;
      return { code: 0, stdout: "" };
    }
    if (versionOutput === null) return { code: 127, stdout: "" };
    return { code: 0, stdout: versionOutput };
  });
  const launch = (output: string | null) => {
    versionOutput = output;
    return refreshCliState();
  };
  return (
    <View>
      <View class="flex-row gap-1">
        <Button onPress={() => void launch(null)}><Text>Launch missing</Text></Button>
        <Button onPress={() => void launch("ear 0.0.1 (schema v1)\n")}><Text>Launch old</Text></Button>
        <Button onPress={() => void launch(`ear ${CURRENT_APP_VERSION} (bundled; protocol ${EXPECTED_CLI_PROTOCOL})\n`)}>
          <Text>Launch current</Text>
        </Button>
        <Button onPress={() => void launch(`ear 0.3.0 (standalone; protocol ${EXPECTED_CLI_PROTOCOL})\n`)}>
          <Text>Launch standalone</Text>
        </Button>
      </View>
      <Text>{`calls: ${calls().join(", ")}`}</Text>
      <CliPrompt />
      <SettingsView embedded />
    </View>
  );
}

mount(CliCheckFixture);
