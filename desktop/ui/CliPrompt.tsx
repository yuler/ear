import { Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  cliInstalling,
  cliPromptHidden,
  cliPromptOpen,
  cliState,
  dismissCliPromptForever,
  installCli,
} from "../cliCheck";
import { t } from "./i18n";
import { settings } from "./settings";

/** One-time launch prompt to install or relink the `ear` CLI. */
export function CliPrompt() {
  const m = () => t(settings().language);
  return (
    <If when={cliPromptOpen()}>
      <View class="mx-auto w-full max-w-[1440px] px-4 pt-2">
        <View class="gap-2 rounded-lg border border-line bg-raised p-3">
          <Text class="text-sm font-semibold text-foreground">{m().cliPromptTitle}</Text>
          <Text class="text-xs leading-relaxed text-muted-foreground">{m().cliPromptDesc}</Text>
          <View class="flex-row items-center gap-2">
            <Button
              disabled={cliInstalling()}
              onPress={() => void installCli()}
              class="rounded-md bg-primary px-2.5 py-1.5 active:opacity-80"
            >
              <Text class="text-xs font-medium text-primary-foreground">
                {cliInstalling()
                  ? m().cliInstalling
                  : cliState() === "mismatched"
                    ? m().cliRelink
                    : m().cliInstall}
              </Text>
            </Button>
            <Button
              onPress={() => cliPromptHidden.set(true)}
              class="rounded-md border border-line px-2.5 py-1.5 active:opacity-80"
            >
              <Text class="text-xs font-medium text-foreground">{m().cliPromptLater}</Text>
            </Button>
            <Button
              onPress={dismissCliPromptForever}
              class="rounded-md border border-line px-2.5 py-1.5 active:opacity-80"
            >
              <Text class="text-xs font-medium text-foreground">{m().cliPromptNever}</Text>
            </Button>
          </View>
        </View>
      </View>
    </If>
  );
}
