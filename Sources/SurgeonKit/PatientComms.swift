// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The two first-class patient-comms languages. English and Spanish ship
/// together from day one — i18n debt starts at zero (product spec, E5).
public enum CommsLanguage: String, Sendable, Equatable, CaseIterable, Codable {
    case en
    case es
}

/// A pre-op + post-op instruction sheet for one procedure in one language.
/// Content is authored at roughly a sixth-grade reading level: short
/// sentences, everyday words, and a plain-language gloss for every clinical
/// term in the same sentence.
public struct InstructionSheet: Sendable, Equatable, Codable {
    /// Display name in the sheet language.
    public let procedureName: String
    public let language: CommsLanguage
    /// Instruction lines, pre-operative.
    public let preOp: [String]
    /// Instruction lines, post-operative.
    public let postOp: [String]
    /// Call-the-office triggers.
    public let warningSigns: [String]
    /// The always-present "your surgeon's instructions override this sheet" line.
    public let overrideNotice: String
}

/// A plain-language consent explainer for one procedure in one language:
/// the goal, the steps, the common risks, and the alternatives — a patient
/// signs nothing they could not repeat back.
public struct ConsentExplainer: Sendable, Equatable, Codable {
    /// Display name in the explainer language.
    public let procedureName: String
    public let language: CommsLanguage
    /// One sentence, plain language.
    public let goal: String
    /// Numbered steps, plain language.
    public let whatHappens: [String]
    /// Common risks, plain language.
    public let risks: [String]
    public let alternatives: [String]
}

/// Deterministic patient-communication generation: instruction sheets and
/// consent explainers per procedure, EN/ES pairs from fixed tables. No LLM,
/// no network — every sheet is data, checked for EN/ES parity, reading
/// level, and determinism. Coverage is explicit: procedures without authored
/// comms data get a refusal that names what is missing, never a generic
/// sheet.
public enum PatientComms {
    /// The procedures that carry authored comms data, sorted for a stable,
    /// checkable order. Exactly twelve today: the original ten plus the
    /// DIEP flap and the tissue expander.
    public static var coveredProcedureIDs: [String] {
        comms.keys.sorted()
    }

    /// The instruction sheet for a procedure in a language, or a refusal
    /// naming the missing data.
    public static func instructionSheet(procedureID: String,
                                        language: CommsLanguage) -> Result<InstructionSheet, String> {
        guard let pair = comms[procedureID] else {
            return .failure(
                "No instruction-sheet data exists for '\(procedureID)'. " +
                "Patient comms content is authored procedure by procedure; " +
                "'\(procedureID)' has none. Kestrel refuses rather than emit a generic sheet.")
        }
        let bundle = pair.bundle(for: language)
        return .success(InstructionSheet(
            procedureName: bundle.procedureName,
            language: language,
            preOp: bundle.preOp,
            postOp: bundle.postOp,
            warningSigns: bundle.warningSigns,
            overrideNotice: OverrideNotice.for(language)))
    }

    /// The consent explainer for a procedure in a language, or a refusal
    /// naming the missing data.
    public static func consentExplainer(procedureID: String,
                                        language: CommsLanguage) -> Result<ConsentExplainer, String> {
        guard let pair = comms[procedureID] else {
            return .failure(
                "No consent-explainer data exists for '\(procedureID)'. " +
                "Patient comms content is authored procedure by procedure; " +
                "'\(procedureID)' has none. Kestrel refuses rather than emit a generic explainer.")
        }
        let bundle = pair.bundle(for: language)
        return .success(ConsentExplainer(
            procedureName: bundle.procedureName,
            language: language,
            goal: bundle.goal,
            whatHappens: bundle.whatHappens,
            risks: bundle.risks,
            alternatives: bundle.alternatives))
    }
}

// MARK: - Fixed tables

/// The override line every sheet carries, in both languages, always: the
/// generic guidance never outranks the surgeon's instructions for this
/// patient.
private enum OverrideNotice {
    static let english =
        "This sheet is general information. Your surgeon's instructions for you always override this sheet."
    static let spanish =
        "Esta hoja es información general. Las instrucciones de su cirujano siempre tienen prioridad sobre esta hoja."

    static func `for`(_ language: CommsLanguage) -> String {
        switch language {
        case .en: return english
        case .es: return spanish
        }
    }
}

/// One language's full comms bundle for a single procedure: sheet content
/// plus consent-explainer content, authored line for line so the EN/ES
/// parity check holds by construction.
private struct LanguageComms {
    let procedureName: String
    let preOp: [String]
    let postOp: [String]
    let warningSigns: [String]
    let goal: String
    let whatHappens: [String]
    let risks: [String]
    let alternatives: [String]
}

/// The EN/ES pair for one procedure. Both bundles are mandatory — there is
/// no such thing as an English-only procedure here.
private struct ProcedureComms {
    let english: LanguageComms
    let spanish: LanguageComms

    func bundle(for language: CommsLanguage) -> LanguageComms {
        switch language {
        case .en: return english
        case .es: return spanish
        }
    }
}

private typealias EN = LanguageComms
private typealias ES = LanguageComms

private extension PatientComms {
    static let comms: [String: ProcedureComms] = [
    "augmentation-mammoplasty": ProcedureComms(
        english: EN(
            procedureName: "Breast augmentation with implants",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Bring a soft support bra with no underwire.",
            ],
            postOp: [
                "Rest often for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Walk a little every day. Walking helps blood flow.",
                "Keep the cut areas clean and dry.",
                "Wear the support bra day and night, except when you shower.",
                "Sleep on your back with your head and chest raised.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for two weeks.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Pain that gets worse instead of better.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "One breast that suddenly gets much bigger, harder, or more painful.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is larger breasts using implants (soft bags that add size and shape).",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut under the breast or in the armpit.",
                "The surgeon makes a pocket and places the implant inside.",
                "The surgeon closes the cut with stitches and puts on a bandage.",
                "You wake up and rest until you are ready to go home.",
            ],
            risks: [
                "Pain, swelling, and bruising for a few weeks.",
                "Bleeding or infection in the wound.",
                "Scar tissue can harden around the implant and change the breast shape.",
                "An implant can leak, move, or ripple over the years.",
                "The breasts may look or feel uneven, and nipples may feel less sensitive.",
                "You may need more surgery in the future.",
            ],
            alternatives: [
                "Do nothing and keep your current breast size.",
                "Wear a padded bra to add size.",
                "Fat transfer (moving fat from another body part to the breast).",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Aumento de mama con implantes",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Lleve un sostén de soporte suave sin aro.",
            ],
            postOp: [
                "Descanse con frecuencia los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Camine un poco cada día. Caminar ayuda a la circulación.",
                "Mantenga limpias y secas las zonas del corte.",
                "Use el sostén de soporte de día y de noche, excepto cuando se duche.",
                "Duerma boca arriba con la cabeza y el pecho elevados.",
                "No levante nada que pese más de cuatro kilos durante dos semanas.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Dolor que empeora en vez de mejorar.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Una mama que de repente se pone mucho más grande, dura o dolorosa.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es agrandar sus mamas con implantes (bolsas suaves que dan tamaño y forma).",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte bajo la mama o en la axila.",
                "El cirujano hace un bolsillo y coloca el implante dentro.",
                "El cirujano cierra el corte con puntos y pone un vendaje.",
                "Usted despierta y descansa hasta poder ir a casa.",
            ],
            risks: [
                "Dolor, hinchazón y moretones por algunas semanas.",
                "Sangrado o infección en la herida.",
                "El tejido cicatricial puede endurecerse alrededor del implante y cambiar la forma de la mama.",
                "Un implante puede perder líquido, moverse o arrugarse con los años.",
                "Las mamas pueden verse o sentirse desiguales, y los pezones pueden quedar menos sensibles.",
                "Es posible que necesite otra cirugía en el futuro.",
            ],
            alternatives: [
                "No hacer nada y mantener el tamaño actual de sus mamas.",
                "Usar un sostén con relleno para dar tamaño.",
                "Transferencia de grasa (mover grasa de otra parte del cuerpo a la mama).",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "reduction-mammoplasty": ProcedureComms(
        english: EN(
            procedureName: "Breast reduction",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Tell your surgeon if you get a cold, cough, or breast infection. Surgery may need to wait.",
            ],
            postOp: [
                "Rest often for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Walk a little every day. Walking helps blood flow.",
                "Wear the support bra day and night, except when you shower.",
                "Sleep on your back with your head and chest raised.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for three weeks.",
                "Keep the cut areas clean and dry.",
                "Small tubes (drains) may sit in the wounds for a few days. The nurse will show you their care.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Pain that gets worse instead of better.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "A nipple that turns dark or forms a black crust.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is smaller, lighter breasts that cause less pain.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut around the nipple and down the breast.",
                "The surgeon removes extra breast tissue, fat, and skin.",
                "The surgeon moves the nipple to its new position and reshapes the breast.",
                "The surgeon closes the cut with stitches and puts on a bandage.",
            ],
            risks: [
                "Pain, swelling, and bruising for a few weeks.",
                "Bleeding or infection in the wound.",
                "Scars on the breasts. They fade but never disappear completely.",
                "Nipples may feel numb (loss of feeling) or less sensitive, sometimes for good.",
                "You may have trouble breastfeeding after this surgery.",
                "Breasts may end up slightly uneven in size or shape.",
            ],
            alternatives: [
                "Do nothing and keep your current breast size.",
                "Lose weight, which sometimes reduces breast size.",
                "Physiotherapy (exercises with a therapist) and pain medicine for neck and back pain.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Reducción de mama",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Avise a su cirujano si le da un resfriado, tos o infección en la mama. Quizá haya que retrasar la cirugía.",
            ],
            postOp: [
                "Descanse con frecuencia los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Camine un poco cada día. Caminar ayuda a la circulación.",
                "Use el sostén de soporte de día y de noche, excepto cuando se duche.",
                "Duerma boca arriba con la cabeza y el pecho elevados.",
                "No levante nada que pese más de cuatro kilos durante tres semanas.",
                "Mantenga limpias y secas las zonas del corte.",
                "Unos tubos pequeños (drenajes) pueden quedar en las heridas por algunos días. La enfermera le enseñará a cuidarlos.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Dolor que empeora en vez de mejorar.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Un pezón que se oscurece o forma una costra negra.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es tener mamas más pequeñas y livianas que causen menos dolor.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte alrededor del pezón y hacia abajo en la mama.",
                "El cirujano retira tejido, grasa y piel adicionales de la mama.",
                "El cirujano mueve el pezón a su nueva posición y da forma a la mama.",
                "El cirujano cierra el corte con puntos y pone un vendaje.",
            ],
            risks: [
                "Dolor, hinchazón y moretones por algunas semanas.",
                "Sangrado o infección en la herida.",
                "Cicatrices en las mamas. Se aclaran, pero nunca desaparecen por completo.",
                "Los pezones pueden quedar adormecidos (pérdida de sensación) o menos sensibles, a veces para siempre.",
                "Puede tener dificultad para amamantar después de esta cirugía.",
                "Las mamas pueden quedar un poco desiguales en tamaño o forma.",
            ],
            alternatives: [
                "No hacer nada y mantener el tamaño actual de sus mamas.",
                "Bajar de peso, lo que a veces reduce el tamaño de las mamas.",
                "Fisioterapia (ejercicios con un terapeuta) y medicamentos para el dolor de cuello y espalda.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "mastopexy": ProcedureComms(
        english: EN(
            procedureName: "Breast lift",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Bring a soft support bra with no underwire.",
            ],
            postOp: [
                "Rest for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Wear the support bra day and night, except when you shower.",
                "Sleep on your back with your head and chest raised.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for two weeks.",
                "Keep the cut areas clean and dry.",
                "Your breasts may feel tight, and nipples may tingle. This usually settles.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Pain that gets worse instead of better.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "A nipple that turns dark, pale, or forms a black crust.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is lifted, firmer breasts with the nipple in a higher position.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut around the nipple and down the breast.",
                "The surgeon removes extra skin and moves the breast tissue up.",
                "The surgeon moves the nipple higher and reshapes the breast.",
                "The surgeon closes the cut with stitches and puts on a bandage.",
            ],
            risks: [
                "Pain, swelling, and bruising for a few weeks.",
                "Bleeding or infection in the wound.",
                "Scars on the breasts. They fade but stay visible.",
                "Nipples may feel numb (loss of feeling) or less sensitive for a while.",
                "The lift can drop again over time, and breasts may be uneven.",
                "Breastfeeding may become harder after this surgery.",
            ],
            alternatives: [
                "Do nothing and keep your breasts as they are.",
                "A well-fitted support bra can improve comfort and shape.",
                "Ask your surgeon about combining the lift with implants or a reduction.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Levantamiento de mama",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Lleve un sostén de soporte suave sin aro.",
            ],
            postOp: [
                "Descanse los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Use el sostén de soporte de día y de noche, excepto cuando se duche.",
                "Duerma boca arriba con la cabeza y el pecho elevados.",
                "No levante nada que pese más de cuatro kilos durante dos semanas.",
                "Mantenga limpias y secas las zonas del corte.",
                "Sus mamas pueden sentirse apretadas y los pezones pueden hormiguear. Esto suele calmarse.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Dolor que empeora en vez de mejorar.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Un pezón que se oscurece, se pone pálido o forma una costra negra.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es levantar y afirmar las mamas, con el pezón en una posición más alta.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte alrededor del pezón y hacia abajo en la mama.",
                "El cirujano retira el exceso de piel y sube el tejido de la mama.",
                "El cirujano sube el pezón y da forma a la mama.",
                "El cirujano cierra el corte con puntos y pone un vendaje.",
            ],
            risks: [
                "Dolor, hinchazón y moretones por algunas semanas.",
                "Sangrado o infección en la herida.",
                "Cicatrices en las mamas. Se aclaran, pero quedan visibles.",
                "Los pezones pueden sentirse adormecidos (pérdida de sensación) o menos sensibles por un tiempo.",
                "El levantamiento puede bajar con el tiempo, y las mamas pueden quedar desiguales.",
                "Amamantar puede volverse más difícil después de esta cirugía.",
            ],
            alternatives: [
                "No hacer nada y dejar sus mamas como están.",
                "Un sostén de soporte bien ajustado puede mejorar la comodidad y la forma.",
                "Pregunte a su cirujano sobre combinar el levantamiento con implantes o una reducción.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "septorhinoplasty": ProcedureComms(
        english: EN(
            procedureName: "Nose surgery (septorhinoplasty)",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Buy saline (salt water) spray and gauze for your nose care at home.",
            ],
            postOp: [
                "Rest quietly for the first day.",
                "Take pain medicine exactly as prescribed.",
                "Sleep with your head raised on two pillows for one week.",
                "Do not blow your nose for one week. Sneeze with your mouth open.",
                "Use saline spray gently, as your surgeon showed you.",
                "Expect bruising and swelling around your eyes and nose.",
                "Do not rest glasses on your nose for two weeks.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Clear fluid leaking from the nose after the first day.",
                "Nose bleeding that does not stop after 15 minutes of steady pinching.",
                "Pain that gets worse instead of better.",
                "A wound that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is a nose that looks better and breathes better.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes cuts inside the nose or under the tip.",
                "The surgeon reshapes bone and cartilage (the firm, flexible parts of the nose).",
                "The surgeon straightens the septum (the wall inside the nose).",
                "The surgeon closes the cuts and puts a hard guard on the nose. You wake up and rest before going home.",
            ],
            risks: [
                "Swelling and bruising around the nose and eyes for one to two weeks.",
                "Bleeding or infection inside the nose.",
                "Numbness (loss of feeling) or stiffness in the nose tip for some months.",
                "Breathing may stay noisy or blocked while swelling heals.",
                "The final shape may not match exactly what you imagined.",
                "You may need a small touch-up surgery later.",
            ],
            alternatives: [
                "Do nothing and keep your nose as it is.",
                "Treat only the breathing problem, without changing the outside shape.",
                "Use medicine or nose strips to help your breathing.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Cirugía de nariz (septorrinoplastia)",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Compre suero salino (agua con sal) en spray y gasa para el cuidado de su nariz.",
            ],
            postOp: [
                "Descanse con calma el primer día.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Duerma con la cabeza elevada en dos almohadas durante una semana.",
                "No se suene la nariz durante una semana. Estornude con la boca abierta.",
                "Use el suero salino con suavidad, como le mostró su cirujano.",
                "Espere moretones e hinchazón alrededor de los ojos y la nariz.",
                "No apoye lentes sobre su nariz durante dos semanas.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Líquido claro que sale de la nariz después del primer día.",
                "Sangrado de nariz que no se detiene después de 15 minutos de presión constante.",
                "Dolor que empeora en vez de mejorar.",
                "Una herida que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es una nariz que se vea mejor y respire mejor.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace cortes dentro de la nariz o bajo la punta.",
                "El cirujano da forma al hueso y al cartílago (las partes firmes y flexibles de la nariz).",
                "El cirujano endereza el tabique (la pared dentro de la nariz).",
                "El cirujano cierra los cortes y coloca un protector rígido sobre la nariz. Usted despierta y descansa antes de ir a casa.",
            ],
            risks: [
                "Hinchazón y moretones alrededor de la nariz y los ojos por una o dos semanas.",
                "Sangrado o infección dentro de la nariz.",
                "Adormecimiento (pérdida de sensación) o rigidez en la punta de la nariz por algunos meses.",
                "La respiración puede seguir ruidosa u obstruida mientras baja la hinchazón.",
                "La forma final puede no ser exactamente la que usted imaginaba.",
                "Puede necesitar una pequeña cirugía de retoque más adelante.",
            ],
            alternatives: [
                "No hacer nada y dejar su nariz como está.",
                "Tratar solo el problema de respiración, sin cambiar la forma externa.",
                "Usar medicamentos o tiras nasales para ayudar a respirar.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "blepharoplasty": ProcedureComms(
        english: EN(
            procedureName: "Eyelid surgery",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear eye makeup or contact lenses on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Bring sunglasses to wear after surgery.",
            ],
            postOp: [
                "Use cold packs gently on your eyes for two days, 15 minutes at a time.",
                "Take pain medicine exactly as prescribed.",
                "Sleep with your head raised on two pillows.",
                "Do not rub your eyes.",
                "Keep the cut areas clean and dry.",
                "Avoid bending down and heavy lifting for one week.",
                "Eye drops may help dryness. Use them as your surgeon directs.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Vision that gets blurry or goes away.",
                "Eyes that are very painful, very red, or sensitive to light.",
                "One eyelid that suddenly droops much more or will not close.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is eyelids that look younger and feel less heavy.",
            whatHappens: [
                "You receive medicine so the surgery does not hurt.",
                "The surgeon makes cuts in the natural folds of the eyelids.",
                "The surgeon removes extra skin, and sometimes fat or muscle.",
                "The surgeon closes the cuts with very fine stitches.",
                "You wake up and rest until you are ready to go home.",
            ],
            risks: [
                "Swollen, bruised eyelids for one to two weeks.",
                "Dry, itchy, or watery eyes for some weeks.",
                "Scars are hidden in the eyelid folds but can stay visible.",
                "Both eyelids may look slightly uneven.",
                "Eyes may not close fully during sleep, usually for a short time.",
                "Very rarely, eyesight can be harmed.",
            ],
            alternatives: [
                "Do nothing and keep your eyelids as they are.",
                "Creams and good sleep can reduce mild puffiness.",
                "A brow lift can sometimes fix heavy upper eyelids.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Cirugía de párpados",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use maquillaje de ojos ni lentes de contacto el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Lleve lentes de sol para usar después de la cirugía.",
            ],
            postOp: [
                "Use compresas frías sobre los ojos durante dos días, 15 minutos cada vez.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Duerma con la cabeza elevada en dos almohadas.",
                "No se frote los ojos.",
                "Mantenga limpias y secas las zonas del corte.",
                "Evite agacharse y levantar objetos pesados durante una semana.",
                "Las gotas para los ojos pueden aliviar la sequedad. Úselas como indique su cirujano.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Visión que se vuelve borrosa o se pierde.",
                "Ojos muy dolorosos, muy rojos o sensibles a la luz.",
                "Un párpado que de repente cae mucho más o no se cierra.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es tener párpados que se vean más jóvenes y se sientan menos pesados.",
            whatHappens: [
                "Usted recibe medicina para que la cirugía no duela.",
                "El cirujano hace cortes en los pliegues naturales de los párpados.",
                "El cirujano retira el exceso de piel y, a veces, grasa o músculo.",
                "El cirujano cierra los cortes con puntos muy finos.",
                "Usted despierta y descansa hasta poder ir a casa.",
            ],
            risks: [
                "Párpados hinchados y con moretones por una o dos semanas.",
                "Ojos secos, con picazón o llorosos por algunas semanas.",
                "Las cicatrices se esconden en los pliegues, pero pueden quedar visibles.",
                "Los dos párpados pueden quedar un poco desiguales.",
                "Los ojos pueden no cerrarse del todo al dormir, por lo general por poco tiempo.",
                "Muy rara vez, la visión puede dañarse.",
            ],
            alternatives: [
                "No hacer nada y dejar sus párpados como están.",
                "Las cremas y un buen descanso pueden reducir la hinchazón leve.",
                "Un levantamiento de frente a veces corrige los párpados superiores caídos.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "rhytidectomy": ProcedureComms(
        english: EN(
            procedureName: "Facelift",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Wash your hair the night before. Do not use hair products on surgery day.",
            ],
            postOp: [
                "Rest for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Sleep on your back with your head raised for one week.",
                "Do not turn your head quickly. Turn your whole body instead.",
                "Keep the cut areas clean and dry.",
                "Expect swelling and bruising for one to two weeks.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for one week.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Face weakness that appears after surgery, like a crooked smile.",
                "Skin around the cuts that turns white, blue, or black.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is a smoother face with less sagging skin.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes cuts around the ear and into the hairline.",
                "The surgeon lifts the skin and tightens the muscle and tissue beneath.",
                "The surgeon removes extra skin and closes the cuts with stitches.",
                "A small tube (drain) may sit under the skin for a day. You rest until you are ready to go home.",
            ],
            risks: [
                "Swelling and bruising for one to two weeks.",
                "Bleeding or infection under the skin.",
                "Numbness (loss of feeling) or tightness in the face and ears for months.",
                "Scars hide in the hairline but can stay visible.",
                "Hair near the scars may thin or not grow back.",
                "The face can sag again over the years.",
            ],
            alternatives: [
                "Do nothing and age naturally.",
                "Skin treatments like laser or peels (chemical skin renewals) improve fine lines.",
                "Fillers (wrinkle injections) soften deep lines for some months.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Estiramiento facial (lifting)",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Lávese el cabello la noche anterior. No use productos para el cabello el día de la cirugía.",
            ],
            postOp: [
                "Descanse los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Duerma boca arriba con la cabeza elevada durante una semana.",
                "No gire la cabeza rápidamente. Gire todo el cuerpo.",
                "Mantenga limpias y secas las zonas del corte.",
                "Espere hinchazón y moretones por una o dos semanas.",
                "No levante nada que pese más de cuatro kilos durante una semana.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Debilidad en la cara que aparece después de la cirugía, como una sonrisa torcida.",
                "Piel alrededor de los cortes que se pone blanca, azul o negra.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es un rostro más liso y con menos piel caída.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace cortes alrededor de la oreja y hacia el nacimiento del cabello.",
                "El cirujano levanta la piel y tensa el músculo y el tejido de abajo.",
                "El cirujano retira el exceso de piel y cierra los cortes con puntos.",
                "Un tubo pequeño (drenaje) puede quedar bajo la piel por un día. Usted descansa hasta poder ir a casa.",
            ],
            risks: [
                "Hinchazón y moretones por una o dos semanas.",
                "Sangrado o infección bajo la piel.",
                "Adormecimiento (pérdida de sensación) o tirantez en la cara y las orejas por meses.",
                "Las cicatrices se esconden en el nacimiento del cabello, pero pueden notarse.",
                "El cabello cerca de las cicatrices puede adelgazarse o no crecer.",
                "El rostro puede volver a caer con los años.",
            ],
            alternatives: [
                "No hacer nada y envejecer de forma natural.",
                "Tratamientos como láser o peelings (renovación química de la piel) mejoran las líneas finas.",
                "Los rellenos (inyecciones para arrugas) suavizan las líneas profundas por algunos meses.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "liposuction": ProcedureComms(
        english: EN(
            procedureName: "Liposuction",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Buy a compression garment (a tight elastic body wrap) in your size.",
            ],
            postOp: [
                "Rest for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Wear the compression garment day and night, except to shower, as your surgeon directs.",
                "Expect swelling and bruising for a few weeks.",
                "Move your legs often to keep blood flowing.",
                "The treated spots may leak a little fluid for a few days.",
                "Do not sit in a bath or pool for two weeks. Shower instead.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "A leg that swells, pains, or turns warm and red.",
                "Skin over the treated area that turns dark or stays deeply numb (loss of feeling).",
                "Pain that gets worse instead of better.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is a slimmer shape in the treated spots, not weight loss.",
            whatHappens: [
                "You receive medicine so the surgery does not hurt.",
                "The surgeon makes small cuts, about the size of a pen tip.",
                "The surgeon softens the fat with a special fluid.",
                "A thin tube sucks out the extra fat through the cuts.",
                "The surgeon closes the cuts and you rest until going home.",
            ],
            risks: [
                "Swelling, bruising, and soreness for a few weeks.",
                "Fluid can collect under the skin and may need draining.",
                "Skin can stay loose, bumpy, or numb (loss of feeling).",
                "The treated spots may gain fat again if your weight rises.",
                "Both sides may end up slightly uneven.",
                "Blood clots (clumps in veins) are rare but serious.",
            ],
            alternatives: [
                "Do nothing and keep your current shape.",
                "Healthy eating and exercise reduce body fat slowly.",
                "Surgery that removes skin and fat, like a tummy tuck, treats looser areas.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Liposucción",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Compre una faja de compresión (una envoltura elástica ajustada) de su talla.",
            ],
            postOp: [
                "Descanse los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Use la faja de compresión de día y de noche, excepto para ducharse, como indique su cirujano.",
                "Espere hinchazón y moretones por algunas semanas.",
                "Mueva las piernas con frecuencia para mantener buena circulación.",
                "Las zonas tratadas pueden soltar un poco de líquido por algunos días.",
                "No se meta en una tina ni en una piscina durante dos semanas. Dúchese.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Una pierna que se hincha, duele o se pone caliente y roja.",
                "Piel sobre la zona tratada que se oscurece o queda muy adormecida (pérdida de sensación).",
                "Dolor que empeora en vez de mejorar.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es una figura más delgada en las zonas tratadas, no bajar de peso.",
            whatHappens: [
                "Usted recibe medicina para que la cirugía no duela.",
                "El cirujano hace cortes pequeños, del tamaño de la punta de un bolígrafo.",
                "El cirujano ablanda la grasa con un líquido especial.",
                "Un tubo delgado extrae la grasa adicional a través de los cortes.",
                "El cirujano cierra los cortes y usted descansa hasta ir a casa.",
            ],
            risks: [
                "Hinchazón, moretones y molestias por algunas semanas.",
                "Se puede juntar líquido bajo la piel que quizá necesite drenaje.",
                "La piel puede quedar floja, irregular o adormecida (pérdida de sensación).",
                "Las zonas tratadas pueden volver a acumular grasa si sube de peso.",
                "Los dos lados pueden quedar un poco desiguales.",
                "Los coágulos de sangre (grumos en las venas) son raros pero graves.",
            ],
            alternatives: [
                "No hacer nada y mantener su figura actual.",
                "Una alimentación sana y el ejercicio reducen la grasa poco a poco.",
                "Una cirugía que retira piel y grasa, como una abdominoplastia, trata zonas más flojas.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "abdominoplasty": ProcedureComms(
        english: EN(
            procedureName: "Tummy tuck",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Do not wear lotion, perfume, or jewelry on surgery day.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Arrange help at home for the first week.",
                "Buy a compression garment (a tight elastic wrap) in your size.",
            ],
            postOp: [
                "Wear the compression garment day and night, except to shower.",
                "Take pain medicine exactly as prescribed.",
                "Sleep slightly bent at the hips for the first week.",
                "Start short walks the day after surgery.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for four weeks.",
                "Keep the cut areas clean and dry.",
                "Walk a little every day. Walking helps blood flow.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "A cut that opens or leaks a lot of fluid.",
                "A leg that swells, pains, or turns warm and red.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is a flatter, firmer belly with the muscles pulled together.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut low on the belly, from hip to hip.",
                "The surgeon lifts the belly skin and pulls the muscles together with stitches.",
                "The surgeon removes extra skin and fat.",
                "The surgeon makes a new opening for the belly button.",
                "The surgeon closes the cuts, and you rest before going home.",
            ],
            risks: [
                "Swelling and bruising for a few weeks.",
                "Fluid can collect under the skin and may need draining.",
                "Numbness (loss of feeling) in the belly skin, often for months.",
                "The scar is long and sits low across the belly.",
                "Wounds can heal slowly or open slightly, mostly in smokers.",
                "Blood clots (clumps in veins) are rare but serious.",
            ],
            alternatives: [
                "Do nothing and keep your belly as it is.",
                "Liposuction removes fat but does not tighten skin or muscles.",
                "Exercise and healthy eating strengthen the belly without surgery.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Abdominoplastia (cirugía del abdomen)",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "No use crema, perfume ni joyas el día de la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Organice ayuda en casa durante la primera semana.",
                "Compre una faja de compresión (una envoltura elástica ajustada) de su talla.",
            ],
            postOp: [
                "Use la faja de compresión de día y de noche, excepto para ducharse.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Duerma un poco encorvado a la altura de la cadera durante la primera semana.",
                "Comience caminatas cortas al día siguiente de la cirugía.",
                "No levante nada que pese más de cuatro kilos durante cuatro semanas.",
                "Mantenga limpias y secas las zonas del corte.",
                "Camine un poco cada día. Caminar ayuda a la circulación.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Un corte que se abre o suelta mucho líquido.",
                "Una pierna que se hincha, duele o se pone caliente y roja.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es un abdomen más plano y firme, con los músculos unidos.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte bajo en el abdomen, de cadera a cadera.",
                "El cirujano levanta la piel del abdomen y une los músculos con puntos.",
                "El cirujano retira el exceso de piel y grasa.",
                "El cirujano hace una nueva abertura para el ombligo.",
                "El cirujano cierra los cortes y usted descansa antes de ir a casa.",
            ],
            risks: [
                "Hinchazón y moretones por algunas semanas.",
                "Se puede juntar líquido bajo la piel que quizá necesite drenaje.",
                "Adormecimiento (pérdida de sensación) en la piel del abdomen, por lo general por meses.",
                "La cicatriz es larga y queda baja a través del abdomen.",
                "Las heridas pueden sanar despacio o abrirse un poco, sobre todo en fumadores.",
                "Los coágulos de sangre (grumos en las venas) son raros pero graves.",
            ],
            alternatives: [
                "No hacer nada y dejar su abdomen como está.",
                "La liposucción retira grasa, pero no tensa la piel ni los músculos.",
                "El ejercicio y una alimentación sana fortalecen el abdomen sin cirugía.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "skin-lesion-excision": ProcedureComms(
        english: EN(
            procedureName: "Removing a skin spot or lump",
            preOp: [
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Ask whether you will be awake. Most of these surgeries use numbing medicine only.",
                "You may eat a light meal before, unless told otherwise.",
                "Tell your surgeon about any new sunburn, rash, or infection in the area.",
                "Arrange a ride home just in case.",
                "Wear comfortable clothes that open in the front.",
                "Bring your medicines list and your questions.",
            ],
            postOp: [
                "Rest for the rest of the day.",
                "Take pain medicine exactly as prescribed.",
                "Keep the bandage on and the wound dry for 24 hours.",
                "After 24 hours, wash gently with soap and water. Pat dry.",
                "Do not soak the wound in a bath or pool for one week.",
                "Stitches usually come out within two weeks at the office.",
                "Watch the spot for redness, swelling, or pus.",
                "Ask when you can return to work. Most people need a day or two.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Pain that gets worse instead of better.",
                "A wound that gets red, warm, swollen, or leaks pus.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "The wound opens or the edges come apart.",
                "Redness that spreads outward from the wound after a few days.",
            ],
            goal: "The goal is to remove a skin spot or lump completely and close the skin.",
            whatHappens: [
                "The surgeon cleans the skin and injects numbing medicine.",
                "You stay awake but feel only pressure or pushing.",
                "The surgeon cuts around the spot, including a small rim of healthy skin.",
                "The removed spot goes to a lab for testing.",
                "The surgeon closes the cut with stitches and covers it with a bandage.",
            ],
            risks: [
                "Pain, swelling, and bruising for a few days.",
                "Bleeding or infection in the wound.",
                "A visible scar, which usually fades over a year.",
                "The spot can come back, and some types need watching.",
                "Lab results may show more treatment is needed.",
                "Skin edges can heal slowly or separate slightly.",
            ],
            alternatives: [
                "Do nothing and watch the spot with your doctor.",
                "Shave or scrape removal, which takes a thinner piece.",
                "Freezing or burning the spot in the office.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Extracción de una mancha o bulto en la piel",
            preOp: [
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "Pregunte si estará despierto. La mayoría de estas cirugías usan solo medicina adormecedora.",
                "Puede comer algo ligero antes, salvo que le indiquen lo contrario.",
                "Avise a su cirujano sobre cualquier quemadura de sol, sarpullido o infección nueva en la zona.",
                "Organice quién lo lleve a casa, por si acaso.",
                "Use ropa cómoda que abra al frente.",
                "Lleve su lista de medicinas y sus preguntas.",
            ],
            postOp: [
                "Descanse por el resto del día.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Mantenga el vendaje puesto y la herida seca durante 24 horas.",
                "Después de 24 horas, lave con suavidad con agua y jabón. Seque dando toques.",
                "No sumerja la herida en una tina ni en una piscina durante una semana.",
                "Los puntos se retiran en el consultorio dentro de dos semanas.",
                "Observe la zona por si aparece enrojecimiento, hinchazón o pus.",
                "Pregunte cuándo puede volver al trabajo. La mayoría necesita uno o dos días.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Dolor que empeora en vez de mejorar.",
                "Una herida que se pone roja, caliente, hinchada o con pus.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "La herida se abre o los bordes se separan.",
                "Enrojecimiento que se extiende desde la herida después de unos días.",
            ],
            goal: "El objetivo es quitar del todo una mancha o bulto y cerrar la piel.",
            whatHappens: [
                "El cirujano limpia la piel e inyecta medicina adormecedora.",
                "Usted permanece despierto, pero solo siente presión o empuje.",
                "El cirujano corta alrededor de la mancha, con un borde pequeño de piel sana.",
                "La muestra extraída se envía a un laboratorio para análisis.",
                "El cirujano cierra el corte con puntos y lo cubre con un vendaje.",
            ],
            risks: [
                "Dolor, hinchazón y moretones por algunos días.",
                "Sangrado o infección en la herida.",
                "Una cicatriz visible, que por lo general se aclara en un año.",
                "La mancha puede volver, y algunos tipos requieren vigilancia.",
                "El resultado del laboratorio puede mostrar que se necesita más tratamiento.",
                "Los bordes de la piel pueden sanar despacio o separarse un poco.",
            ],
            alternatives: [
                "No hacer nada y vigilar la mancha con su médico.",
                "Afeitado o raspado, que retira una capa más delgada.",
                "Congelar o quemar la mancha en el consultorio.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "carpal-tunnel-release": ProcedureComms(
        english: EN(
            procedureName: "Carpal tunnel release",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Tell your surgeon clearly which hand is having surgery.",
                "You may be awake during surgery. Ask what to expect.",
                "Eat a light meal before, unless your surgeon says not to.",
                "Arrange a ride home. You may not drive with a bandaged hand.",
                "Wear loose sleeves that roll up easily.",
            ],
            postOp: [
                "Rest and raise your hand above your heart for the first days.",
                "Take pain medicine exactly as prescribed.",
                "Wiggle your fingers often to keep them from getting stiff.",
                "Keep the bandage clean and dry. Do not remove it yourself.",
                "An ice pack wrapped in a towel helps swelling, 15 minutes at a time.",
                "Do not lift anything heavier than a coffee cup for one week.",
                "You may get hand exercises. Do them exactly as shown.",
                "Ask your surgeon when you can drive and return to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "Fingers that turn white, blue, or stay very swollen.",
                "Numbness (loss of feeling) that gets worse after surgery.",
                "Bleeding that does not stop after 15 minutes of firm pressure.",
                "A bandaged area that starts leaking fluid or smells bad.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is to free the pinched nerve in the wrist, easing pain and tingling.",
            whatHappens: [
                "You receive numbing medicine in the wrist, sometimes with light sleep medicine.",
                "The surgeon makes a small cut at the base of the palm.",
                "The surgeon cuts the tight band of tissue (ligament) pressing the nerve.",
                "The tunnel around the nerve opens, and pressure drops right away.",
                "The surgeon closes the cut with stitches and wraps the hand.",
            ],
            risks: [
                "A sore palm for some weeks or months.",
                "Swelling, bruising, or tenderness along the cut.",
                "Numbness (loss of feeling) or tingling that lasts longer, rarely for good.",
                "Weakness in the hand that usually improves with time and exercises.",
                "The scar can stay tender for months.",
                "In rare cases, symptoms come back and need more treatment.",
            ],
            alternatives: [
                "Do nothing. Mild symptoms may stay the same for a while.",
                "Wear a wrist splint (a stiff brace), especially at night.",
                "A cortisone shot (an injection that calms swelling) in the wrist.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Liberación del túnel del carpo",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "Dígale claramente a su cirujano qué mano se va a operar.",
                "Puede estar despierto durante la cirugía. Pregunte qué esperar.",
                "Coma algo ligero antes, salvo que su cirujano indique lo contrario.",
                "Organice quién lo llevará a casa. Quizá no pueda conducir con la mano vendada.",
                "Use mangas anchas que se puedan subir con facilidad.",
            ],
            postOp: [
                "Descanse y mantenga la mano elevada por encima del corazón los primeros días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Mueva los dedos con frecuencia para que no se pongan rígidos.",
                "Mantenga el vendaje limpio y seco. No se lo quite usted mismo.",
                "Una bolsa de hielo con toalla calma la hinchazón, 15 minutos cada vez.",
                "No levante nada más pesado que una taza durante una semana.",
                "Puede recibir ejercicios para la mano. Hágalos tal como se los mostraron.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "Dedos que se ponen blancos, azules o permanecen muy hinchados.",
                "Adormecimiento (pérdida de sensación) que empeora después de la cirugía.",
                "Sangrado que no se detiene después de 15 minutos de presión firme.",
                "Un área vendada que empieza a soltar líquido o huele mal.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es liberar el nervio apretado de la muñeca para calmar dolor y hormigueo.",
            whatHappens: [
                "Usted recibe medicina adormecedora en la muñeca, a veces con medicina ligera para dormir.",
                "El cirujano hace un pequeño corte en la base de la palma.",
                "El cirujano corta la banda tensa de tejido (ligamento) que presiona el nervio.",
                "El túnel alrededor del nervio se abre y la presión baja de inmediato.",
                "El cirujano cierra el corte con puntos y envuelve la mano.",
            ],
            risks: [
                "Una palma adolorida por algunas semanas o meses.",
                "Hinchazón, moretones o sensibilidad a lo largo del corte.",
                "Adormecimiento (pérdida de sensación) u hormigueo que dura más, rara vez para siempre.",
                "Debilidad en la mano que por lo general mejora con el tiempo y ejercicios.",
                "La cicatriz puede quedar sensible por meses.",
                "En casos raros, los síntomas vuelven y necesitan más tratamiento.",
            ],
            alternatives: [
                "No hacer nada. Los síntomas leves pueden quedarse iguales por un tiempo.",
                "Usar una férula en la muñeca (un soporte rígido), sobre todo de noche.",
                "Una inyección de cortisona (una inyección que calma la hinchazón) en la muñeca.",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "free-flap-breast": ProcedureComms(
        english: EN(
            procedureName: "Breast reconstruction with a DIEP flap",
            preOp: [
                "Stop smoking now. This surgery needs strong blood flow to heal.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "You will stay in the hospital for several days. Pack a small bag.",
                "Do not eat or drink after midnight the night before surgery.",
                "Practice sleeping and resting on your back.",
                "Arrange help at home for two to four weeks after surgery.",
                "Ask any questions before surgery day. Bring them written down.",
            ],
            postOp: [
                "You will rest in the hospital for three to five days.",
                "Take pain medicine exactly as prescribed.",
                "Nothing may press on your new breast.",
                "Nurses will check the new breast's color and warmth often.",
                "Walk a little every day, starting the day after surgery.",
                "Do not lift anything heavier than five pounds (about two kilograms) for six weeks.",
                "Keep both cut areas clean and dry: belly and breast.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "The new breast that turns pale, blue, cool, or very swollen.",
                "Belly pain that gets worse, or the belly cut opening.",
                "No gas passed for a full day after surgery.",
                "A leg that swells, pains, or turns warm and red.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is a new breast built from your own belly skin and fat.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut across the lower belly.",
                "The surgeon takes belly skin and fat, keeping its blood vessels attached.",
                "The surgeon moves this tissue (the flap) to the chest.",
                "Using a microscope, the surgeon connects the flap's vessels to chest vessels.",
                "The surgeon shapes the new breast and closes all cuts.",
                "You wake up in the recovery area and move to a hospital room.",
            ],
            risks: [
                "Pain, swelling, and bruising at both the belly and breast.",
                "Bleeding or infection that needs more surgery or medicine.",
                "The flap's blood flow can fail. This is rare but needs urgent surgery.",
                "Belly weakness or a bulge (a pushing out of the belly wall).",
                "Numbness (loss of feeling) in the belly skin and new breast.",
                "Recovery is slow. Full healing takes six to eight weeks or more.",
            ],
            alternatives: [
                "Do nothing. You may use a breast prosthesis (a soft artificial breast) in your bra.",
                "Reconstruction with an implant or a tissue expander (a small balloon).",
                "Reconstruction with muscle from your back (a latissimus flap).",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Reconstrucción de mama con colgajo DIEP",
            preOp: [
                "Deje de fumar ahora. Esta cirugía necesita buena circulación para sanar.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "Usted se quedará en el hospital varios días. Prepare una bolsa pequeña.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "Practique dormir y descansar boca arriba.",
                "Organice ayuda en casa por dos a cuatro semanas después de la cirugía.",
                "Haga sus preguntas antes del día de la cirugía. Llévelas escritas.",
            ],
            postOp: [
                "Usted descansará en el hospital de tres a cinco días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Nada debe presionar su nueva mama.",
                "Las enfermeras revisarán el color y la temperatura de la nueva mama con frecuencia.",
                "Camine un poco cada día, empezando el día después de la cirugía.",
                "No levante nada que pese más de dos kilos durante seis semanas.",
                "Mantenga limpias y secas ambas zonas del corte: abdomen y mama.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "La nueva mama que se pone pálida, azul, fría o muy hinchada.",
                "Dolor de abdomen que empeora, o el corte del abdomen que se abre.",
                "No expulsar gases durante todo un día después de la cirugía.",
                "Una pierna que se hincha, duele o se pone caliente y roja.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es una nueva mama hecha con su propia piel y grasa del abdomen.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte en la parte baja del abdomen.",
                "El cirujano toma piel y grasa del abdomen, con sus vasos sanguíneos unidos.",
                "El cirujano traslada este tejido (el colgajo) al pecho.",
                "Con un microscopio, el cirujano conecta los vasos del colgajo con los del pecho.",
                "El cirujano da forma a la nueva mama y cierra todos los cortes.",
                "Usted despierta en la sala de recuperación y pasa a un cuarto del hospital.",
            ],
            risks: [
                "Dolor, hinchazón y moretones tanto en el abdomen como en la mama.",
                "Sangrado o infección que requiere más cirugía o medicamentos.",
                "El flujo sanguíneo del colgajo puede fallar. Es raro, pero requiere cirugía urgente.",
                "Debilidad o abultamiento del abdomen (una protuberancia en la pared abdominal).",
                "Adormecimiento (pérdida de sensación) en la piel del abdomen y la nueva mama.",
                "La recuperación es lenta. La sanación completa tarda de seis a ocho semanas o más.",
            ],
            alternatives: [
                "No hacer nada. Puede usar una prótesis externa (una mama artificial suave) en el sostén.",
                "Reconstrucción con implante o con expansor de tejido (un pequeño globo).",
                "Reconstrucción con músculo de la espalda (colgajo de dorsal ancho).",
                "Hable con su cirujano sobre otras opciones.",
            ])),

    "tissue-expander-breast": ProcedureComms(
        english: EN(
            procedureName: "Breast reconstruction with a tissue expander",
            preOp: [
                "Stop smoking now. Smoking slows healing.",
                "Tell your surgeon every medicine, vitamin, and herb you take.",
                "Ask which medicines to stop before surgery. Blood thinners (medicines that prevent clots) matter most.",
                "Do not eat or drink after midnight the night before surgery.",
                "Arrange a ride home. You cannot drive after anesthesia (medicine that makes you sleep).",
                "Ask an adult to stay with you the first night.",
                "Plan for office visits. The expander is filled slowly over weeks.",
                "Wear a soft front-opening shirt on surgery day.",
            ],
            postOp: [
                "Rest for the first two days.",
                "Take pain medicine exactly as prescribed.",
                "Wear the soft bra or bandage your surgeon gives you.",
                "Each fill feels tight but should not hurt much.",
                "Come to every fill visit. Fills usually happen every one to two weeks.",
                "Do not lift anything heavier than ten pounds (about four kilograms) for two weeks.",
                "Sleep on your back with your head and chest raised.",
                "Ask your surgeon when you can drive and go back to work.",
            ],
            warningSigns: [
                "Fever above 101°F (38.3°C).",
                "The expander area that suddenly gets flatter, bigger, or more painful.",
                "A red, hot breast with fever, even weeks after surgery.",
                "Pain that gets worse instead of better.",
                "A cut area that gets red, warm, swollen, or leaks pus.",
                "Chest pain or sudden trouble breathing. Call emergency services right away.",
            ],
            goal: "The goal is to slowly stretch skin to make room for a future implant.",
            whatHappens: [
                "You receive medicine so you sleep and feel no pain.",
                "The surgeon makes a cut, often along the old scar.",
                "The surgeon opens a pocket under the chest muscle or skin.",
                "The surgeon places the expander (an empty balloon) inside the pocket.",
                "The surgeon adds a little salt water to start and closes the cuts.",
                "Over weeks, salt water is added at visits until the pocket stretches enough.",
                "A second surgery later swaps the expander for the final implant.",
            ],
            risks: [
                "Pain, swelling, and bruising for a few weeks.",
                "Bleeding or infection around the expander.",
                "The expander can leak or move and need replacing.",
                "The skin over the expander can thin or break down.",
                "Fills may hurt more than expected. The schedule can slow down.",
                "Reconstruction takes months and more than one surgery.",
            ],
            alternatives: [
                "Do nothing. You may use a breast prosthesis (a soft artificial breast) in your bra.",
                "Reconstruction with your own tissue (a flap from belly or back).",
                "Direct implant placement, when there is enough skin.",
                "Talk with your surgeon about other options.",
            ]),
        spanish: ES(
            procedureName: "Reconstrucción de mama con expansor de tejido",
            preOp: [
                "Deje de fumar ahora. Fumar retrasa la curación.",
                "Dígale a su cirujano todas las medicinas, vitaminas y hierbas que toma.",
                "Pregunte qué medicinas debe dejar antes de la cirugía. Los anticoagulantes (medicinas que evitan coágulos) son los más importantes.",
                "No coma ni beba después de la medianoche del día anterior a la cirugía.",
                "Organice quién lo llevará a casa. No puede conducir después de la anestesia (medicina que lo hace dormir).",
                "Pida a un adulto que se quede con usted la primera noche.",
                "Planee visitas al consultorio. El expansor se llena poco a poco durante semanas.",
                "Use una camisa suave que abra al frente el día de la cirugía.",
            ],
            postOp: [
                "Descanse los primeros dos días.",
                "Tome el medicamento para el dolor exactamente como se lo recetaron.",
                "Use el sostén suave o el vendaje que le dé su cirujano.",
                "Cada llenado se siente apretado, pero no debe doler mucho.",
                "Vaya a todas las citas de llenado. Los llenados suelen ser cada una o dos semanas.",
                "No levante nada que pese más de cuatro kilos durante dos semanas.",
                "Duerma boca arriba con la cabeza y el pecho elevados.",
                "Pregunte a su cirujano cuándo puede conducir y volver al trabajo.",
            ],
            warningSigns: [
                "Fiebre de más de 38.3 °C.",
                "La zona del expansor que de repente se aplana, se agranda o duele más.",
                "Una mama roja y caliente con fiebre, incluso semanas después de la cirugía.",
                "Dolor que empeora en vez de mejorar.",
                "Una zona del corte que se pone roja, caliente, hinchada o con pus.",
                "Dolor en el pecho o dificultad repentina para respirar. Llame a emergencias de inmediato.",
            ],
            goal: "El objetivo es estirar la piel poco a poco para un futuro implante.",
            whatHappens: [
                "Usted recibe medicina para dormir y no sentir dolor.",
                "El cirujano hace un corte, muchas veces junto a la cicatriz anterior.",
                "El cirujano abre un bolsillo bajo el músculo o la piel del pecho.",
                "El cirujano coloca el expansor (un globo vacío) dentro del bolsillo.",
                "El cirujano agrega un poco de agua salada para empezar y cierra los cortes.",
                "Durante semanas se agrega agua salada en cada visita para estirar la piel.",
                "Una segunda cirugía cambia después el expansor por el implante final.",
            ],
            risks: [
                "Dolor, hinchazón y moretones por algunas semanas.",
                "Sangrado o infección alrededor del expansor.",
                "El expansor puede perder agua o moverse y necesitar reemplazo.",
                "La piel sobre el expansor puede adelgazarse o romperse.",
                "Los llenados pueden doler más de lo esperado. El ritmo puede ir más lento.",
                "La reconstrucción tarda meses y requiere más de una cirugía.",
            ],
            alternatives: [
                "No hacer nada. Puede usar una prótesis externa (una mama artificial suave) en el sostén.",
                "Reconstrucción con su propio tejido (un colgajo del abdomen o la espalda).",
                "Colocación directa de un implante, cuando hay suficiente piel.",
                "Hable con su cirujano sobre otras opciones.",
            ])),
]
}

// MARK: - Plain-text rendering

extension InstructionSheet {
    /// Deterministic plain-text rendering for copy, export, and printing.
    public func plainText() -> String {
        let title: String
        let before: String
        let after: String
        let warnings: String
        switch language {
        case .en:
            title = "PATIENT INSTRUCTIONS"
            before = "BEFORE SURGERY"
            after = "AFTER SURGERY"
            warnings = "WARNING SIGNS — CALL THE OFFICE"
        case .es:
            title = "INSTRUCCIONES PARA EL PACIENTE"
            before = "ANTES DE LA CIRUGÍA"
            after = "DESPUÉS DE LA CIRUGÍA"
            warnings = "SEÑALES DE ALARMA — LLAME AL CONSULTORIO"
        }
        var lines: [String] = []
        lines.append("\(title) — \(procedureName)")
        lines.append("")
        lines.append(before)
        lines.append(contentsOf: preOp.map { "- \($0)" })
        lines.append("")
        lines.append(after)
        lines.append(contentsOf: postOp.map { "- \($0)" })
        lines.append("")
        lines.append(warnings)
        lines.append(contentsOf: warningSigns.map { "- \($0)" })
        lines.append("")
        lines.append(overrideNotice)
        return lines.joined(separator: "\n")
    }
}

extension ConsentExplainer {
    /// Deterministic plain-text rendering for copy, export, and printing.
    public func plainText() -> String {
        let title: String
        let goalHeading: String
        let stepsHeading: String
        let risksHeading: String
        let alternativesHeading: String
        switch language {
        case .en:
            title = "CONSENT EXPLAINER"
            goalHeading = "THE GOAL"
            stepsHeading = "WHAT HAPPENS"
            risksHeading = "COMMON RISKS"
            alternativesHeading = "ALTERNATIVES"
        case .es:
            title = "EXPLICACIÓN DEL CONSENTIMIENTO"
            goalHeading = "EL OBJETIVO"
            stepsHeading = "QUÉ SUCEDE"
            risksHeading = "RIESGOS COMUNES"
            alternativesHeading = "ALTERNATIVAS"
        }
        var lines: [String] = []
        lines.append("\(title) — \(procedureName)")
        lines.append("")
        lines.append(goalHeading)
        lines.append(goal)
        lines.append("")
        lines.append(stepsHeading)
        for (index, step) in whatHappens.enumerated() {
            lines.append("\(index + 1). \(step)")
        }
        lines.append("")
        lines.append(risksHeading)
        lines.append(contentsOf: risks.map { "- \($0)" })
        lines.append("")
        lines.append(alternativesHeading)
        lines.append(contentsOf: alternatives.map { "- \($0)" })
        return lines.joined(separator: "\n")
    }
}
