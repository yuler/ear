import { expect, test } from "nsh/test";
import {
  activeBookmarkIndices,
  activeNotes,
  activeStarredWords,
  emptyStudyState,
  loadStudyState,
  mergeStudyState,
  normalizeStudyState,
  saveStudyState,
  studyFilePath,
  withBookmarkToggled,
  withNoteUpdated,
  withProgressUpdated,
  withStarredWordToggled,
  type StudyFileIO,
  type SyncedStudyState,
} from "./store";

function createMemoryIO(): { io: StudyFileIO; files: Map<string, string> } {
  const files = new Map<string, string>();
  const io: StudyFileIO = {
    exists: async (p) => files.has(p),
    mkdir: async () => {},
    readFile: async (p) => {
      const data = files.get(p);
      if (data === undefined) throw new Error(`ENOENT: ${p}`);
      return data;
    },
    writeFile: async (p, data) => {
      files.set(p, data);
    },
  };
  return { io, files };
}

test("mergeStudyState resolves progress by LWW with lexicographic deviceId tie-break", () => {
  const a: SyncedStudyState = {
    ...emptyStudyState("vid12345678"),
    progress: {
      positionSec: 120,
      durationSec: 600,
      sentenceIndex: 10,
      totalSentences: 100,
      updatedAt: 1000,
      deviceId: "dev-a",
      deviceName: "Mac",
    },
    updatedAt: 1000,
  };
  const bNewer: SyncedStudyState = {
    ...emptyStudyState("vid12345678"),
    progress: {
      positionSec: 245.5,
      durationSec: 600,
      sentenceIndex: 42,
      totalSentences: 100,
      updatedAt: 1005,
      deviceId: "dev-0",
      deviceName: "iPhone",
    },
    updatedAt: 1005,
  };
  const mergedNewer = mergeStudyState(a, bNewer);
  expect(mergedNewer.progress?.positionSec).toBe(245.5);
  expect(mergedNewer.progress?.deviceId).toBe("dev-0");
  expect(mergedNewer.updatedAt).toBe(1005);

  // Exact timestamp tie: lexicographically larger deviceId wins regardless of arg order.
  const bTie: SyncedStudyState = {
    ...emptyStudyState("vid12345678"),
    progress: {
      positionSec: 90,
      durationSec: 600,
      sentenceIndex: 8,
      totalSentences: 100,
      updatedAt: 1000,
      deviceId: "dev-z",
      deviceName: "iPad",
    },
    updatedAt: 1000,
  };
  expect(mergeStudyState(a, bTie).progress?.deviceId).toBe("dev-z");
  expect(mergeStudyState(bTie, a).progress?.deviceId).toBe("dev-z");
});

test("mergeStudyState unions bookmarks, starredWords, notes, completed and honors tombstones & tie-breaks", () => {
  const local: SyncedStudyState = {
    videoId: "abc12345678",
    progress: null,
    completed: { value: false, updatedAt: 500 },
    bookmarks: {
      "1": { present: true, updatedAt: 100 },
      "2": { present: true, updatedAt: 200 },
      "3": { present: false, updatedAt: 300 },
    },
    starredWords: {
      resilient: { present: true, updatedAt: 150 },
      ephemeral: { present: false, updatedAt: 250 },
    },
    notes: {
      "1": { text: "old note", deleted: false, updatedAt: 100 },
      "2": { text: "", deleted: true, updatedAt: 400 },
      "3": { text: "tie note", deleted: false, updatedAt: 500 },
    },
    updatedAt: 500,
  };

  const incoming: SyncedStudyState = {
    videoId: "abc12345678",
    progress: null,
    completed: { value: true, updatedAt: 500 },
    bookmarks: {
      "1": { present: false, updatedAt: 150 }, // newer tombstone wins
      "3": { present: true, updatedAt: 300 }, // tie -> present == true wins
      "4": { present: true, updatedAt: 120 }, // union adds new key
    },
    starredWords: {
      resilient: { present: false, updatedAt: 150 }, // tie -> present == true wins
      ephemeral: { present: true, updatedAt: 200 }, // older -> tombstone stays
      nuance: { present: true, updatedAt: 600 }, // union adds new key
    },
    notes: {
      "1": { text: "updated note", deleted: false, updatedAt: 180 }, // newer text wins
      "2": { text: "resurrected?", deleted: false, updatedAt: 350 }, // older -> tombstone stays
      "3": { text: "", deleted: true, updatedAt: 500 }, // tie -> !deleted wins
    },
    updatedAt: 600,
  };

  const merged = mergeStudyState(local, incoming);
  expect(merged.completed).toEqual({ value: true, updatedAt: 500 });
  expect(merged.bookmarks["1"]).toEqual({ present: false, updatedAt: 150 });
  expect(merged.bookmarks["2"]).toEqual({ present: true, updatedAt: 200 });
  expect(merged.bookmarks["3"]).toEqual({ present: true, updatedAt: 300 });
  expect(merged.bookmarks["4"]).toEqual({ present: true, updatedAt: 120 });

  expect(merged.starredWords.resilient).toEqual({ present: true, updatedAt: 150 });
  expect(merged.starredWords.ephemeral).toEqual({ present: false, updatedAt: 250 });
  expect(merged.starredWords.nuance).toEqual({ present: true, updatedAt: 600 });

  expect(merged.notes["1"]).toEqual({ text: "updated note", deleted: false, updatedAt: 180 });
  expect(merged.notes["2"]).toEqual({ text: "", deleted: true, updatedAt: 400 });
  expect(merged.notes["3"]).toEqual({ text: "tie note", deleted: false, updatedAt: 500 });
  expect(merged.updatedAt).toBe(600);

  expect([...activeBookmarkIndices(merged)].sort((x, y) => x - y)).toEqual([2, 3, 4]);
  expect([...activeStarredWords(merged)].sort()).toEqual(["nuance", "resilient"]);
  expect(activeNotes(merged)).toEqual({ 1: "updated note", 3: "tie note" });
});

test("mutator helpers toggle bookmarks/starredWords, tombstone empty notes, and update progress", () => {
  let state = emptyStudyState("vid1");
  state = withBookmarkToggled(state, 5, 1000);
  expect(activeBookmarkIndices(state).has(5)).toBe(true);
  state = withBookmarkToggled(state, 5, 1001);
  expect(activeBookmarkIndices(state).has(5)).toBe(false);
  expect(state.bookmarks["5"]).toEqual({ present: false, updatedAt: 1001 });

  state = withStarredWordToggled(state, "“Resilient,”", 1002);
  expect(activeStarredWords(state).has("resilient")).toBe(true);
  state = withStarredWordToggled(state, "resilient", 1003);
  expect(activeStarredWords(state).has("resilient")).toBe(false);

  state = withNoteUpdated(state, 12, "great phrasing", 1004);
  expect(activeNotes(state)).toEqual({ 12: "great phrasing" });
  state = withNoteUpdated(state, 12, "   ", 1005);
  expect(activeNotes(state)).toEqual({});
  expect(state.notes["12"]).toEqual({ text: "", deleted: true, updatedAt: 1005 });

  state = withProgressUpdated(
    state,
    {
      positionSec: 42.5,
      durationSec: 120,
      sentenceIndex: 7,
      totalSentences: 20,
      deviceId: "hub-1",
      deviceName: "My Mac",
    },
    1010,
  );
  expect(state.progress?.positionSec).toBe(42.5);
  expect(state.progress?.updatedAt).toBe(1010);
  expect(state.updatedAt).toBe(1010);
});

test("saveStudyState merges with existing on-disk JSON before writing so concurrent updates survive", async () => {
  const { io, files } = createMemoryIO();
  const baseDataDir = "/tmp/ear-study-test";
  const path = studyFilePath("vid999", baseDataDir);
  expect(path).not.toBeNull();
  expect(path!.endsWith("/study/vid999.json")).toBe(true);

  // Seed disk with a remote bookmark & progress written by `ear serve`.
  const remote = withProgressUpdated(
    withBookmarkToggled(emptyStudyState("vid999"), 3, 2000),
    {
      positionSec: 180,
      durationSec: 600,
      sentenceIndex: 20,
      totalSentences: 80,
      deviceId: "ios-1",
      deviceName: "iPhone",
    },
    2000,
  );
  files.set(path!, JSON.stringify(remote));

  // Local client saves a note without having seen the remote bookmark yet.
  const localNote = withNoteUpdated(emptyStudyState("vid999"), 12, "local note", 2005);
  const saved = await saveStudyState(localNote, { baseDataDir, io });

  expect(activeBookmarkIndices(saved).has(3)).toBe(true);
  expect(saved.progress?.deviceId).toBe("ios-1");
  expect(activeNotes(saved)).toEqual({ 12: "local note" });

  const reloaded = await loadStudyState("vid999", { baseDataDir, io });
  expect(reloaded).toEqual(normalizeStudyState(saved, "vid999"));
});
