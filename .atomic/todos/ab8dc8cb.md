{
  "id": "ab8dc8cb",
  "title": "D3: UI wiring — DictateView mic toggle + ScribeModel.appendDictation",
  "tags": [
    "mission:packaging-speech"
  ],
  "status": "done",
  "created_at": "2026-10-14T02:14:53.326Z"
}

ScribeModel.appendDictation(_:) forwards to engine begin on demand, no parsing logic in the model; dictation controller wiring. DictateView: mic toggle button with readiness state, refusal messages in warning style under the field, live transcript in the dictation TextEditor. Parse flow unchanged.
