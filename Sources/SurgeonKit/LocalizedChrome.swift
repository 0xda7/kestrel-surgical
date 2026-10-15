// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// EN/ES product chrome as fixed, check-gated data. These tables lived in
// the app layer until the enterprise-polish audit; they moved into
// SurgeonKit for the same reason FirstLaunchStore did — a string pair that
// lives where the gate cannot reach it is a pair that drifts. Every table
// is key-addressed with CaseIterable keys, so the parity check can prove
// per key that both languages carry a non-empty string; a missing
// translation reads back as "" and fails the gate instead of rendering a
// blank control.
//
// Spanish follows the comms conventions (formal usted, plain words, no
// regional pins), so patient comms, onboarding, help, and the patient
// sheet chrome speak one voice.

// MARK: - Onboarding (first-launch sheet)

/// Every string the three-screen first-launch sheet shows.
public enum OnboardingTextKey: String, CaseIterable, Sendable {
    case stepTitle
    case back
    case next
    case seeItWork
    case languageHeading
    case languageNote
    case privacyHeading
    case doctrineLocalTitle
    case doctrineLocalBody
    case doctrineCloudTitle
    case doctrineCloudBody
    case doctrineSignTitle
    case doctrineSignBody
    case tourHeading
    case tourBody
    case tourSynthetic
}

/// Fixed EN/ES strings for the onboarding sheet. Authored data, never
/// generated; a key missing from one language's table reads back as "" and
/// the parity check fails.
public enum OnboardingCopy {
    public static func string(_ key: OnboardingTextKey, language: CommsLanguage) -> String {
        table(for: language)[key] ?? ""
    }

    static func table(for language: CommsLanguage) -> [OnboardingTextKey: String] {
        switch language {
        case .en:
            return [
                .stepTitle: "First launch — 3 steps",
                .back: "Back",
                .next: "Next",
                .seeItWork: "See It Work",
                .languageHeading: "Choose your language",
                .languageNote: "You can change this any time; patient sheets and consent explainers are available in both languages.",
                .privacyHeading: "Privacy, in plain words",
                .doctrineLocalTitle: "Everything stays on this Mac.",
                .doctrineLocalBody: "Your dictation, notes, and patient information are processed and stored on this computer only.",
                .doctrineCloudTitle: "The cloud is never used.",
                .doctrineCloudBody: "No audio, no text, no identifiers are ever sent to any server.",
                .doctrineSignTitle: "The surgeon signs every note.",
                .doctrineSignBody: "Kestrel drafts; you review, correct, and sign. Nothing leaves this machine without you.",
                .tourHeading: "See it work",
                .tourBody: "Load the synthetic Dr. Synth sample dictation into the scribe and walk the three steps yourself: Dictate, Review, Output.",
                .tourSynthetic: "Dr. Synth is fictional — the sample contains no real patient.",
            ]
        case .es:
            return [
                .stepTitle: "Primer inicio — 3 pasos",
                .back: "Atrás",
                .next: "Siguiente",
                .seeItWork: "Verlo funcionar",
                .languageHeading: "Elija su idioma",
                .languageNote: "Puede cambiarlo en cualquier momento; las hojas para el paciente y las explicaciones de consentimiento existen en ambos idiomas.",
                .privacyHeading: "Privacidad, en palabras simples",
                .doctrineLocalTitle: "Todo permanece en esta Mac.",
                .doctrineLocalBody: "El dictado, las notas y los datos del paciente se procesan y se guardan únicamente en esta computadora.",
                .doctrineCloudTitle: "La nube nunca se usa.",
                .doctrineCloudBody: "Ningún audio, texto ni identificador se envía a ningún servidor.",
                .doctrineSignTitle: "El cirujano firma cada nota.",
                .doctrineSignBody: "Kestrel redacta; usted revisa, corrige y firma. Nada sale de esta computadora sin usted.",
                .tourHeading: "Véalo funcionar",
                .tourBody: "Cargue el dictado sintético de muestra del Dr. Synth y recorra usted mismo los tres pasos: Dictar, Revisar, Exportar.",
                .tourSynthetic: "El Dr. Synth es ficticio — la muestra no contiene ningún paciente real.",
            ]
        }
    }
}

// MARK: - Patient sheet chrome (CommsView)

/// The headings and fixed chrome of the patient-comms surface, shipped in
/// the sheet's language (a Spanish sheet wears Spanish chrome, whatever the
/// app's own language is).
public enum CommsChromeKey: String, CaseIterable, Sendable {
    case instructionsTitle
    case beforeSurgery
    case afterSurgery
    case warningSigns
    case explainerTitle
    case goalHeading
    case stepsHeading
    case risksHeading
    case alternativesHeading
}

public enum CommsChrome {
    public static func string(_ key: CommsChromeKey, language: CommsLanguage) -> String {
        table(for: language)[key] ?? ""
    }

    static func table(for language: CommsLanguage) -> [CommsChromeKey: String] {
        switch language {
        case .en:
            return [
                .instructionsTitle: "Patient instructions",
                .beforeSurgery: "Before surgery",
                .afterSurgery: "After surgery",
                .warningSigns: "Warning signs — call the office",
                .explainerTitle: "Consent explainer",
                .goalHeading: "The goal",
                .stepsHeading: "What happens",
                .risksHeading: "Common risks",
                .alternativesHeading: "Alternatives",
            ]
        case .es:
            return [
                .instructionsTitle: "Instrucciones para el paciente",
                .beforeSurgery: "Antes de la cirugía",
                .afterSurgery: "Después de la cirugía",
                .warningSigns: "Señales de alarma — llame al consultorio",
                .explainerTitle: "Explicación del consentimiento",
                .goalHeading: "El objetivo",
                .stepsHeading: "Qué sucede",
                .risksHeading: "Riesgos comunes",
                .alternativesHeading: "Alternativas",
            ]
        }
    }
}

// MARK: - In-app help (Help window)

/// One help topic: a stable, language-independent key plus title and body
/// in the requested language. Bodies are short plain paragraphs separated
/// by blank lines — the help window renders them verbatim, the same
/// fixed-data doctrine every other surface follows.
public struct HelpTopic: Sendable, Equatable {
    public let key: String
    public let title: String
    public let body: String

    public init(key: String, title: String, body: String) {
        self.key = key
        self.title = title
        self.body = body
    }
}

/// The in-app help content, EN/ES, fixed data. The help window is chrome;
/// every sentence it shows comes from here so the parity check can hold
/// both languages to the same table of contents.
public enum HelpContent {
    public static func topics(for language: CommsLanguage) -> [HelpTopic] {
        switch language {
        case .en: return english
        case .es: return spanish
        }
    }

    static var english: [HelpTopic] {
        [
            HelpTopic(
                key: "flow",
                title: "The three steps",
                body: "Dictate: type, paste, or dictate the case. Review: confirm or correct what Kestrel parsed — every field is editable. Output: copy or export the finished note. Forward is disabled until the note can build honestly; the reason is always shown next to the button."),
            HelpTopic(
                key: "refusals",
                title: "Why Kestrel refuses",
                body: "Kestrel refuses rather than guesses. Ambiguous laterality (both sides named), an unrecognized procedure, or a dictated number-word becomes a refusal with a named fix — never a silent default. A refusal is not an error; it is the app handing the decision to you."),
            HelpTopic(
                key: "dictation",
                title: "Dictating on this Mac",
                body: "Press Dictate and speak. Recognition runs entirely on this device; audio and text never leave the machine. If on-device recognition is unavailable, Kestrel says so and you type — it never falls back to a server."),
            HelpTopic(
                key: "cpt",
                title: "CPT suggestions and approval",
                body: "Kestrel suggests codes derived only from documented facts, with modifiers (50, RT, LT, 59) where the documentation supports them. Codes attach to the note only when you approve them. Procedures that are component-coded produce a refusal with a reason, not a plausible-looking guess."),
            HelpTopic(
                key: "teaching",
                title: "Teaching copy and risk grades",
                body: "The teaching copy is your dictation scrubbed of identifiers, with a redaction report. Each copy carries a release-risk grade: A low risk, B replaced, C review needed, D supervised export. Grade C and D mean a human looks before it leaves — the app asks you to acknowledge the review-candidate count before the copy is exported or copied."),

            HelpTopic(
                key: "patient",
                title: "Patient sheets in English and Spanish",
                body: "From the Output step, Patient Sheet shows a pre- and post-operative instruction sheet plus a plain-language consent explainer for the procedure, in English or Spanish. Your instructions always override the sheet."),
            HelpTopic(
                key: "knowledge",
                title: "The knowledge base",
                body: "Press ⌘K to ask the bundled patient-education corpus a question. Answers quote the documents verbatim with citations. When the corpus cannot support an answer, Kestrel abstains and says why. Dosage questions always abstain."),
            HelpTopic(
                key: "export",
                title: "Export and the audit trail",
                body: "Export .txt writes the note, approved codes, teaching copy, and the de-identification report as one file. Export PDF writes the same document as a paginated PDF with the audit line on every page. Every artifact that leaves the app — .txt and PDF exports, patient sheets, and clipboard copies of the note or teaching copy — is recorded in a hash-chained audit log stored on this Mac; the chain detects tampering and refuses to extend a log it cannot prove."),
            HelpTopic(
                key: "privacy",
                title: "Privacy: nothing leaves this Mac",
                body: "Dictation, notes, de-identification, coding suggestions, and knowledge answers are produced entirely on this machine by deterministic code. No cloud service is used, and none can be configured: the Settings field refuses every address that is not a loopback on this Mac. The only network the app can perform is a Test Connection probe to that endpoint — and nothing in the product depends on it."),
            HelpTopic(
                key: "shortcuts",
                title: "Keyboard shortcuts",
                body: "Every menu action has a keyboard path. ⌘N new note · ⌘⇧N new case · ⌘S save the bound draft · ⌘⏎ continue (parse, generate) · ⌘→ continue from the scribe flow · ⌘← back · ⌘1 cases · ⌘2 scribe · ⌘3 knowledge base · ⌘4 help · ⌘\\ toggle sidebar · ⌘K knowledge base window · ⌘? help window · ⌘/ the full shortcut sheet · ⌘E export PDF · ⌘⇧C copy the finished note · ⌘, settings · ⌘W close window · ⌘Q quit · ⌘Z undo · ⌘⇧Z redo · ⏎ confirms the open sheet · esc cancels it. Choose Help → Keyboard Shortcuts (⌘/) for the whole list with the menu each action lives in."),
        ]
    }

    static var spanish: [HelpTopic] {
        [
            HelpTopic(
                key: "flow",
                title: "Los tres pasos",
                body: "Dictar: escriba, pegue o dicte el caso. Revisar: confirme o corrija lo que Kestrel interpretó — todos los campos son editables. Exportar: copie o exporte la nota terminada. El botón para avanzar se desactiva hasta que la nota puede generarse con honestidad; el motivo siempre se muestra junto al botón."),
            HelpTopic(
                key: "refusals",
                title: "Por qué Kestrel se rehúsa",
                body: "Kestrel se rehúsa antes que adivinar. Una lateralidad ambigua (se nombran ambos lados), un procedimiento no reconocido o un número dictado con palabras se convierten en una negativa con la solución indicada — nunca en un valor silencioso. Una negativa no es un error; es la aplicación entregándole la decisión a usted."),
            HelpTopic(
                key: "dictation",
                title: "Dictar en esta Mac",
                body: "Pulse Dictar y hable. El reconocimiento se ejecuta por completo en este equipo; el audio y el texto nunca salen de la máquina. Si el reconocimiento en el dispositivo no está disponible, Kestrel lo indica y usted escribe — nunca recurre a un servidor."),
            HelpTopic(
                key: "cpt",
                title: "Sugerencias de CPT y aprobación",
                body: "Kestrel sugiere códigos derivados únicamente de los hechos documentados, con modificadores (50, RT, LT, 59) donde la documentación los respalda. Los códigos se adjuntan a la nota solo cuando usted los aprueba. Los procedimientos codificados por componentes producen una negativa con su motivo, no una suposición verosímil."),
            HelpTopic(
                key: "teaching",
                title: "Copia docente y grados de riesgo",
                body: "La copia docente es su dictado sin identificadores, acompañado de un informe de depuración. Cada copia lleva un grado de riesgo de publicación: A riesgo bajo, B reemplazado, C requiere revisión, D exportación supervisada. Los grados C y D significan que una persona revisa antes de que salga: la aplicación le pide reconocer el conteo de términos pendientes antes de exportar o copiar."),
            HelpTopic(
                key: "patient",
                title: "Hojas para el paciente en inglés y español",
                body: "Desde el paso Exportar, Hoja del paciente muestra las instrucciones pre y postoperatorias más una explicación del consentimiento en lenguaje claro para el procedimiento, en inglés o español. Sus instrucciones siempre tienen prioridad sobre la hoja."),
            HelpTopic(
                key: "knowledge",
                title: "La base de conocimientos",
                body: "Pulse ⌘K para preguntar al corpus de educación al paciente incluido. Las respuestas citan los documentos textualmente. Cuando el corpus no puede sustentar una respuesta, Kestrel se abstiene y explica por qué. Las preguntas sobre dosis siempre se abstienen."),
            HelpTopic(
                key: "export",
                title: "Exportación y registro de auditoría",
                body: "Exportar .txt escribe la nota, los códigos aprobados, la copia docente y el informe de desidentificación en un solo archivo. Exportar PDF escribe el mismo documento como un PDF paginado con la línea de auditoría en cada página. Todo artefacto que sale de la aplicación — exportaciones .txt y PDF, hojas del paciente y copias al portapapeles de la nota o la copia docente — se registra en una bitácora de auditoría con cadena de hash guardada en esta Mac; la cadena detecta manipulaciones y se rehúsa a extender una bitácora que no puede probar."),
            HelpTopic(
                key: "privacy",
                title: "Privacidad: nada sale de esta Mac",
                body: "El dictado, las notas, la desidentificación, las sugerencias de códigos y las respuestas de conocimientos se producen por completo en esta máquina con código determinista. No se usa ningún servicio en la nube y no se puede configurar ninguno: el campo de Ajustes rechaza toda dirección que no sea de bucle local en esta Mac. La única red que la aplicación puede realizar es una prueba de conexión a ese servidor — y nada del producto depende de ello."),
            HelpTopic(
                key: "shortcuts",
                title: "Atajos de teclado",
                body: "Cada acción del menú tiene su camino por teclado. ⌘N nota nueva · ⌘⇧N caso nuevo · ⌘S guardar el borrador vinculado · ⌘⏎ continuar (interpretar, generar) · ⌘→ continuar desde el flujo del escriba · ⌘← atrás · ⌘1 casos · ⌘2 escriba · ⌘3 base de conocimientos · ⌘4 ayuda · ⌘\\ barra lateral · ⌘K ventana de la base de conocimientos · ⌘? ventana de ayuda · ⌘/ la hoja completa de atajos · ⌘E exportar PDF · ⌘⇧C copiar la nota terminada · ⌘, ajustes · ⌘W cerrar ventana · ⌘Q salir · ⌘Z deshacer · ⌘⇧Z rehacer · ⏎ confirma la hoja abierta · esc la cancela. Elija Ayuda → Atajos de teclado (⌘/) para la lista completa con el menú donde vive cada acción."),
        ]
    }
}
