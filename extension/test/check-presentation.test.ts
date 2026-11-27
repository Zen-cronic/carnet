// Port of carnet ios/CarnetTests/CheckPresentationTests.swift: every test of the check screen's logic.
// Left out (not part of the gate): LedgerMapping (notebook) lines, SourceLine, CheckView error copy,
// OfflineReadyChip and Theme tests. theKillTestScreenIsUnchangedByTheGuards is in replay-parity.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { lex, fact, mistake as mk, present, text, change, kept, stripFact } from "./helpers.ts";
import { AnswerChecker, type Mistake } from "../src/gate/answer-checker.ts";
import { CheckPresentation, DiffExplainer, RewriteGuard, Tokenizer, WordDiff, exportPresentation, upheldSentence } from "../src/gate/check-presentation.ts";
import { FactVerifier } from "../src/gate/answer-checker.ts";

const input = "Hier, j'ai entré dans la garage.";
const correctedDefault = "Hier, je suis entré dans le garage.";
const p0 = (mistakes: Mistake[], corrected?: string) => present(input, corrected ?? correctedDefault, mistakes);
const auxiliary = mk("j'ai entré", "auxiliary", [], "je suis entré", "Entrer takes être.");
const facts = (c: { facts: { text: string; status: unknown; fact?: unknown }[] } | undefined) => c?.facts.map(stripFact);
const checked = { kind: "checked" }, fromDictionary = { kind: "fromDictionary" };
const corrected = (modelSaid: string) => ({ kind: "corrected", modelSaid });

test("marks each mistake in the learner's own words", () => {
  const p = p0([auxiliary, mk("la garage", "gender", [], "le garage", "Garage is a masculine noun.")]);
  assert.deepEqual(p.cards.map((c) => c.wrong), ["j'ai entré", "la garage"]);
  assert.ok(p.cards.every((c) => c.source === "model"));
  assert.deepEqual(p.runs, [text("Hier, "), change("j'ai", "je suis"), text(" entré dans "), change("la", "le"), text(" garage.")]);
});

test("quotes the change when the listed correction is not in the sentence", () => {
  const p = p0([mk("j'ai entré", "auxiliary", [fact("auxiliary", "entrer", "avoir")], "rentré", "Wrong.")], "Hier, je suis entré dans la garage.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].wrong, "j'ai");
  assert.equal(p.cards[0].right, "je suis");
  assert.deepEqual(facts(p.cards[0]), [{ text: "entrer takes être in the passé composé", status: corrected("avoir") }]);
});

test("merges mistakes that describe the same change", () => {
  const p = p0([
    mk("j'ai entré", "auxiliary", [], "je suis entré", "Entrer takes être."),
    mk("j'ai", "auxiliary", [fact("auxiliary", "entrer", "être")], "je suis", ""),
  ], "Hier, je suis entré dans la garage.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].wrong, "j'ai");
  assert.equal(p.cards[0].explanation, "Entrer takes être.");
  assert.equal(p.cards[0].facts.length, 1);
});

test("hides a form fact that repeats the wrong word", () => {
  const p = present("Elle est entré.", "Elle est entrée.", [mk("entré", "agreement", [fact("agreement", "entrer", "entré")], "entrée", "")]);
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].facts.length, 0);
});

test("leaves out a listed mistake the corrected sentence did not make", () => {
  const p = p0([auxiliary, mk("dans", "other", [], "vers", "")], "Hier, je suis entré dans la garage.");
  assert.deepEqual(p.cards.map((c) => c.wrong), ["j'ai entré"]);
  assert.ok(!p.runs.some((r) => r.kind === "change" && r.wrong === "dans" && r.right === "vers"));
});

test("verdict ignores a correction on a mistake that was left out", () => {
  const p = p0([auxiliary, mk("dans", "gender", [fact("gender", "garage", "féminin")], "vers", "")], "Hier, je suis entré dans la garage.");
  assert.notEqual(p.chip, "corrected_by_dictionary");
});

test("hides a correction the learner already wrote", () => {
  assert.equal(p0([mk("entré", "other", [], "ai entré", "")], input).cards.length, 0);
});

test("adds a card for a change no mistake explains", () => {
  const p = p0([auxiliary]);
  const diff = p.cards.filter((c) => c.source === "diff");
  assert.equal(diff.length, 1);
  assert.equal(diff[0].wrong, "la");
  assert.equal(diff[0].right, "le");
  assert.deepEqual(facts(diff[0]), [{ text: "garage is masculine", status: fromDictionary }]);
  assert.ok(p.runs.some((r) => r.kind === "change" && r.wrong === "la" && r.right === "le"));
});

test("explains an unlisted auxiliary change from the dictionary", () => {
  const p = p0([mk("la garage", "gender", [], "le garage", "")]);
  const diff = p.cards.find((c) => c.source === "diff");
  assert.equal(diff?.wrong, "j'ai");
  assert.equal(diff?.right, "je suis");
  assert.equal(diff?.facts[0]?.text, "entrer takes être in the passé composé");
});

test("marks a change the dictionary cannot explain as fixed without explanation", () => {
  // carnet 8242bfd: the Swift test now uses "dans" -> "à"; an added content word is no fix at all.
  const card = p0([], "Hier, j'ai entré à la garage.").cards[0];
  assert.equal(card?.source, "diff");
  assert.equal(card?.wrong, "dans");
  assert.equal(card?.right, "à");
  assert.equal(card?.facts.length, 0);
  assert.equal(card?.explanation, null);
  assert.ok(p0([], "Hier, j'ai entré dans la grande garage.").isClean);
});

test("hides corrections that repeat the original", () => {
  const p = p0([mk("dans", "other", [], "dans", "")], input);
  assert.equal(p.cards.length, 0);
  assert.ok(p.isClean);
  assert.deepEqual(p.runs, [text(input)]);
});

test("shows only facts the dictionary confirmed or corrected", () => {
  const p = p0([mk("la garage", "gender", [fact("gender", "garage", "féminin"), fact("gender", "zzzz", "masculin")], "le garage", ""), auxiliary]);
  const gender = p.cards.find((c) => c.wrong === "la garage");
  assert.deepEqual(facts(gender), [{ text: "garage is masculine", status: corrected("feminine") }]);
  assert.equal(p.chip, "corrected_by_dictionary");
});

test("confirmed facts are marked checked", () => {
  const p = p0([mk("j'ai entré", "auxiliary", [fact("auxiliary", "entrer", "être")], "je suis entré", "")]);
  assert.deepEqual(facts(p.cards[0]), [{ text: "entrer takes être in the passé composé", status: checked }]);
  assert.equal(p.chip, "checked");
});

test("keeps a space after a replaced elision", () => {
  const p = present("Il voit l'arbre.", "Il voit une arbre.");
  assert.deepEqual(p.runs, [text("Il voit "), change("l'", "une "), text("arbre.")]);
});

test("a ligature spelled out is not a change", () => {
  assert.ok(present("Ma sœur chante.", "Ma soeur chante.", [mk("sœur", "other", [], "soeur", "")]).isClean);
});

test("adds the dictionary fact to a listed mistake without one", () => {
  const p = p0([mk("j'ai", "auxiliary", [], "je suis", "Use the other auxiliary.")], "Hier, je suis entré dans la garage.");
  assert.deepEqual(facts(p.cards[0]), [{ text: "entrer takes être in the passé composé", status: fromDictionary }]);
});

test("only the noun the article goes with backs an article swap", () => {
  assert.equal(DiffExplainer.explain(["la"], ["le"], ["salle", "de", "bain"], lex), null);
  assert.equal(DiffExplainer.explain(["une"], ["un"], ["carte", "de", "crédit"], lex), null);
  assert.equal(DiffExplainer.explain(["le"], ["la"], ["livre", "de", "cuisine"], lex), null);
  assert.equal(DiffExplainer.explain(["la"], ["le"], ["bus", "de", "nuit"], lex), "bus is masculine");
  assert.equal(DiffExplainer.explain(["un"], ["une"], ["jeune", "fille", "du"], lex), "fille is feminine");
  const p = present("Je range la salle de bain.", "Je range le salle de bain.");
  assert.deepEqual(p.cards.map((c) => c.right), ["le"]);
  assert.deepEqual(p.cards[0].facts, []);
  assert.equal(p.chip, "unchecked");
});

test("a word mostly used as an adjective never backs an article swap", () => {
  assert.ok(lex.isModifier("autre"));
  assert.ok(lex.isModifier("seules"));
  assert.ok(!lex.isModifier("salle"));
  assert.equal(DiffExplainer.explain(["une"], ["un"], ["autre", "fois"], lex), null);
  assert.equal(DiffExplainer.explain(["un"], ["une"], ["autre", "chose"], lex), "chose is feminine");
  assert.equal(DiffExplainer.explain(["la"], ["le"], ["seule", "chose", "qui"], lex), null);
  assert.equal(DiffExplainer.firstNoun(["propre", "chambre"], lex)?.lemma, "chambre");
  assert.equal(DiffExplainer.firstNoun(["autre"], lex), null);
  assert.deepEqual(FactVerifier.gender("autre", "masculin", lex), { kind: "unverifiable" });
  const p = present("Je reviens une autre fois.", "Je reviens un autre fois.", [mk("une autre", "gender", [fact("gender", "autre", "masculin")], "un autre", "")]);
  assert.equal(p.cards.length, 1);
  assert.deepEqual(p.cards[0].facts, []);
});

test("a change whose fact the dictionary corrects keeps the learner's words", () => {
  const p = present("Je range la salle.", "Je range le salle.", [mk("la salle", "gender", [fact("gender", "salle", "masculin")], "le salle", "Salle is masculine.")]);
  assert.equal(p.corrected, "Je range la salle.");
  assert.equal(p.cards.length, 0);
  assert.equal(p.upheld.length, 1);
  const item = p.upheld[0];
  assert.equal(item.words, "la salle");
  assert.equal(item.rejected, "le salle");
  assert.deepEqual(stripFact(item.fact), { text: "salle is feminine", status: corrected("masculine") });
  assert.equal(upheldSentence(item), "Your words were right: salle is feminine. The model said masculine.");
  assert.deepEqual(p.runs, [text("Je range "), kept("la salle"), text(".")]);
  assert.equal(p.chip, "checked");
  const shown = exportPresentation(p);
  assert.equal(shown.errors.length, 0);
  assert.deepEqual(shown.upheld?.map((u) => u.span), ["la salle"]);
});

test("a turned-down change leaves the real fix beside it", () => {
  const p = present("Hier, j'ai entré dans la salle.", "Hier, je suis entré dans le salle.", [
    mk("j'ai entré", "auxiliary", [fact("auxiliary", "entrer", "être")], "je suis entré", ""),
    mk("la salle", "gender", [], "le salle", "Salle is masculine, so it takes le."),
  ]);
  assert.equal(p.corrected, "Hier, je suis entré dans la salle.");
  assert.deepEqual(p.cards.map((c) => c.right), ["je suis entré"]);
  assert.deepEqual(p.upheld.map((u) => u.fact.text), ["salle is feminine"]);
  assert.equal(p.chip, "checked");
});

test("a turned-down auxiliary swap keeps the learner's auxiliary", () => {
  const p = present("Le colis est arrivé hier.", "Le colis a arrivé hier.", [mk("est arrivé", "auxiliary", [fact("auxiliary", "arriver", "avoir")], "a arrivé", "")]);
  assert.equal(p.corrected, "Le colis est arrivé hier.");
  assert.equal(p.cards.length, 0);
  assert.equal(p.upheld[0]?.words, "est arrivé");
  assert.equal(upheldSentence(p.upheld[0]), "Your words were right: arriver takes être in the passé composé. The model said avoir.");
});

test("a corrected fact is not a trust moment when the learner was wrong too", () => {
  const wrong = present("Je range un salle.", "Je range le salle.", [mk("un salle", "gender", [fact("gender", "salle", "masculin")], "le salle", "")]);
  assert.equal(wrong.upheld.length, 0);
  assert.equal(wrong.corrected, "Je range le salle.");
  const fix = present("Je coupe la fromage.", "Je coupe le fromage.", [mk("la fromage", "gender", [fact("gender", "fromage", "féminin")], "le fromage", "")]);
  assert.equal(fix.upheld.length, 0);
  assert.deepEqual(facts(fix.cards[0]), [{ text: "fromage is masculine", status: corrected("feminine") }]);
  assert.equal(fix.chip, "corrected_by_dictionary");
});

test("leaves out an accent change to a word the dictionary does not know", () => {
  const i = "Il ouvre la fenêtre.";
  const p = present(i, "Il ouvre la fenétre.", [mk("fenêtre", "other", [], "fenétre", "")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
  assert.deepEqual(p.runs, [text(i)]);
});

test("leaves out a misspelt small word", () => {
  const i = "Il mange chez sa tante.";
  const p = present(i, "Il mange chéz sa tante.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out an unexplained swap for another word", () => {
  const i = "J'aime regarder les oiseaux.";
  const p = present(i, "J'aime observer les oiseaux.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
  assert.deepEqual(p.runs, [text(i)]);
});

test("leaves out an unexplained accent change that makes another word", () => {
  const i = "Il pose la pomme sur la table.";
  const p = present(i, "Il pose la pomme sûr la table.", [mk("sur", "other", [], "sûr", "")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out a swap even when the model gave a reason", () => {
  const i = "J'aime regarder les oiseaux.";
  const p = present(i, "J'aime observer les oiseaux.", [mk("regarder", "other", [], "observer", "Observer means to watch closely.")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("keeps the real fix and drops the non-word beside it", () => {
  const p = present("Elle pose une pomme sur le table, près de la fenêtre.", "Elle pose une pomme sur la table, près de la fenétre.", [
    mk("le table", "gender", [fact("gender", "table", "féminin")], "la table", "Table is feminine."),
    mk("fenêtre", "other", [], "fenétre", "Spelling."),
  ]);
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].wrong, "le table");
  assert.equal(p.cards[0].right, "la table");
  assert.equal(p.corrected, "Elle pose une pomme sur la table, près de la fenêtre.");
  assert.deepEqual(p.runs, [text("Elle pose une pomme sur "), change("le", "la"), text(" table, près de la fenêtre.")]);
});

test("keeps the article fix in the same stretch as a non-word", () => {
  const p = present("Il ouvre le fenêtre.", "Il ouvre la fenétre.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].wrong, "le");
  assert.equal(p.cards[0].right, "la");
  assert.deepEqual(facts(p.cards[0]), [{ text: "fenêtre is feminine", status: fromDictionary }]);
  assert.equal(p.corrected, "Il ouvre la fenêtre.");
});

test("keeps an accent fix to a known word", () => {
  const p = present("Il ferme la fenetre.", "Il ferme la fenêtre.");
  assert.deepEqual(p.cards.map((c) => c.wrong), ["fenetre"]);
  assert.deepEqual(p.cards.map((c) => c.right), ["fenêtre"]);
  assert.equal(p.corrected, "Il ferme la fenêtre.");
});

test("does not call an elision swap a gender fix", () => {
  const p = present("Il ouvre l'armoire.", "Il ouvre une armoire.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].facts.length, 0);
});

test("puts back an elision without a space", () => {
  const t = "Il ouvre une armoire.";
  const lo = t.indexOf("une");
  assert.equal(CheckPresentation.replacing([{ range: { lo, hi: lo + 3 }, with: "l'" }], t), "Il ouvre l'armoire.");
});

test("leaves out an adjective moved out of agreement with the subject", () => {
  const i = "La rivière est très glacée.";
  const p = present(i, "La rivière est très glacé.", [mk("glacée", "agreement", [], "glacé", "The adjective agrees with the subject.")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out an adjective moved out of agreement with the noun before it", () => {
  const i = "Elle commande une soupe chaude.";
  const p = present(i, "Elle commande une soupe chaud.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out a participle moved out of agreement with a pronoun subject", () => {
  assert.ok(present("Elles sont fatiguées après le concert.", "Elles sont fatigués après le concert.").isClean);
});

test("keeps a real agreement fix", () => {
  assert.deepEqual(present("La rivière n'est pas glacé.", "La rivière n'est pas glacée.").cards.map((c) => c.right), ["glacée"]);
  assert.deepEqual(present("Ils sont fatigué.", "Ils sont fatigués.").cards.map((c) => c.right), ["fatigués"]);
});

test("keeps an agreement change the sentence does not settle", () => {
  assert.deepEqual(present("Le chat de ma voisine est noire.", "Le chat de ma voisine est noir.").cards.map((c) => c.right), ["noir"]);
  assert.deepEqual(present("Je suis fatiguée.", "Je suis fatigué.").cards.map((c) => c.right), ["fatigué"]);
});

test("leaves out a phrase replaced by other words", () => {
  const i = "Nous déjeunons à la cantine.";
  const p = present(i, "Nous déjeunons chez nous.", [mk("à la cantine", "other", [], "chez nous", "More natural.")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out deleted words", () => {
  const i = "Elle a quitté la boutique sans ses gants.";
  const p = present(i, "Elle a quitté la boutique.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("keeps the deletion of a word typed twice", () => {
  const p = present("Il lit lit le journal.", "Il lit le journal.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.corrected, "Il lit le journal.");
});

test("leaves out a clipped word written out in full", () => {
  const i = "On va au ciné ce week-end.";
  const p = present(i, "On va au cinéma ce week-end.", [mk("ciné", "other", [], "cinéma", "Use the full word.")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("keeps the auxiliary fix beside a word swap and puts the word back", () => {
  const p = present("Le resto a devenu célèbre.", "Le restaurant est devenu célèbre.", [mk("resto", "other", [], "restaurant", "Restaurant is the full word.")]);
  assert.equal(p.corrected, "Le resto est devenu célèbre.");
  assert.deepEqual(p.cards.map((c) => c.wrong), ["a"]);
  assert.deepEqual(p.cards.map((c) => c.right), ["est"]);
  assert.deepEqual(facts(p.cards[0]), [{ text: "devenir takes être in the passé composé", status: fromDictionary }]);
  assert.deepEqual(p.runs, [text("Le resto "), change("a", "est"), text(" devenu célèbre.")]);
});

test("drops a form change that only fits a deleted phrase", () => {
  const i = "Les invités ont filé sans saluer l'hôte.";
  const p = present(i, "Les invités ont salué l'hôte.", [mk("saluer", "conjugation", [], "salué", "Past participle after avoir.")]);
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("leaves out a preposition turned into a verb with no verb reading", () => {
  const i = "La boulangerie ouvre à sept heures.";
  const p = present(i, "La boulangerie ouvre a sept heures.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("keeps the agreement fix beside a preposition swap that was left out", () => {
  const p = present("Elle est descendu à la cave.", "Elle est descendue a la cave.");
  assert.equal(p.corrected, "Elle est descendue à la cave.");
  assert.deepEqual(p.cards.map((c) => c.right), ["descendue"]);
});

test("leaves out a swap of subject pronoun", () => {
  const i = "On est allés au concert.";
  const p = present(i, "Nous sommes allés au concert.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
});

test("keeps the participle agreement after a possessive and a verb", () => {
  assert.equal(present("Mon amie a devenu célèbre.", "Mon amie est devenue célèbre.").corrected, "Mon amie est devenue célèbre.");
});

test("keeps grammar word swaps and non-word fixes", () => {
  assert.deepEqual(present("Il à fini.", "Il a fini.").cards.map((c) => c.right), ["a"]);
  assert.deepEqual(present("La vendeuse à fermé la caisse.", "La vendeuse a fermé la caisse.").cards.map((c) => c.right), ["a"]);
  assert.deepEqual(present("Ils son descendus.", "Ils sont descendus.").cards.map((c) => c.right), ["sont"]);
  assert.deepEqual(present("Ils ont lisé le journal.", "Ils ont lu le journal.").cards.map((c) => c.right), ["lu"]);
});

test("leaves out an accent dropped from a participle after an auxiliary", () => {
  for (const [i, c] of [
    ["Il est tombé dans la rue.", "Il est tombe dans la rue."],
    ["Nous avons marché au parc.", "Nous avons marche au parc."],
    ["Ils sont passés au marché.", "Ils sont passes au marché."],
    ["Je ne suis pas monté au grenier.", "Je ne suis pas monte au grenier."],
  ]) {
    const p = present(i, c);
    assert.ok(p.isClean, i);
    assert.equal(p.corrected, i);
  }
});

test("keeps a real accent fix after an auxiliary", () => {
  assert.deepEqual(present("Il a mange une pomme.", "Il a mangé une pomme.").cards.map((c) => c.right), ["mangé"]);
  assert.deepEqual(present("Le train est arrive tard.", "Le train est arrivé tard.").cards.map((c) => c.right), ["arrivé"]);
  const a = Tokenizer.tokens("Le vélo passé au garage"), b = Tokenizer.tokens("Le vélo passe au garage");
  assert.ok(!RewriteGuard.dropsParticipleAccent({ old: { lo: 2, hi: 3 }, new: { lo: 2, hi: 3 } }, a, b, lex));
});

test("leaves out a negation taken out", () => {
  for (const [i, c] of [
    ["Ma montre ne marche plus.", "Ma montre marche toujours."],
    ["Elle n'aime pas le froid.", "Elle aime le froid."],
    ["Je ne trouve pas mes clés.", "Je ne trouve plus mes clés."],
    ["Il ne boit jamais de café.", "Il boit souvent du café."],
  ]) {
    const p = present(i, c);
    assert.ok(p.isClean, i);
    assert.equal(p.corrected, i);
  }
});

test("leaves out an adverb swapped for its opposite", () => {
  for (const [i, c] of [
    ["Nous partons tôt le matin.", "Nous partons tard le matin."],
    ["Il arrive toujours à l'heure.", "Il arrive jamais à l'heure."],
    ["Elle mange beaucoup de légumes.", "Elle mange peu de légumes."],
  ]) assert.ok(present(i, c).isClean, i);
});

test("keeps a negation fix", () => {
  assert.equal(present("Je sais pas.", "Je ne sais pas.").cards.length, 1);
  assert.equal(present("Il mange pas de viande.", "Il ne mange pas de viande.").corrected, "Il ne mange pas de viande.");
});

test("leaves out a possessive put for an article", () => {
  const i = "Elle prend un café avec une collègue.";
  const p = present(i, "Elle prend un café avec sa collègue.");
  assert.ok(p.isClean);
  assert.equal(p.corrected, i);
  assert.ok(present("Il a lu le journal.", "Il a lu son journal.").isClean);
});

test("keeps a gender fix written with a possessive", () => {
  const p = present("J'ai perdu un clé.", "J'ai perdu ma clé.");
  assert.deepEqual(p.cards.map((c) => c.right), ["ma"]);
  assert.deepEqual(facts(p.cards[0]), [{ text: "clé is feminine", status: fromDictionary }]);
});

test("leaves out en for the standard à with a vehicle you ride", () => {
  for (const [i, c] of [["Il va au bureau à pied.", "Il va au bureau en pied."], ["Elle rentre à moto.", "Elle rentre en moto."]]) {
    const p = present(i, c);
    assert.ok(p.isClean, i);
    assert.equal(p.corrected, i);
  }
});

test("keeps preposition fixes toward the standard form", () => {
  assert.deepEqual(present("Je vais au parc en vélo.", "Je vais au parc à vélo.").cards.map((c) => c.right), ["à"]);
  assert.deepEqual(present("Il part à voiture.", "Il part en voiture.").cards.map((c) => c.right), ["en"]);
});

test("the iPhone false alarms are left out", () => {
  const m = (span: string, correction: string, fs: [string, string, string][]) => mk(span, "other", fs.map(([k, w, v]) => fact(k, w, v)), correction, "");
  const cases: [string, string, Mistake[]][] = [
    ["J'ai traversé la forêt à vélo.", "J'ai traversé la forêt en vélo.", [m("forést", "forést", [["gender", "forést", "feminin"]]), m("en", "en", [["auxiliary", "en", "avoir"]]), m("bé", "bé", [["form", "bé", "avoir"]])]],
    ["La souris de mon ordinateur ne marche plus.", "La souris de mon ordinateur marche toujours.", [m("ordinateur", "ordinateur", [["gender", "ordinateur", "masculin"], ["agreement", "marche", "present"]]), m("ne", "marche", [["auxiliary", "ne", "avoir"]])]],
    ["Nous sommes arrivés à la gare à midi.", "Nous sommes arrives à la gare à midi.", [m("nous", "nous", [["agreement", "nous", "nous"]]), m("à", "à", [["auxiliary", "à", "à"]])]],
    ["Je suis rentré du travail à dix-neuf heures.", "Je suis rentre du travail a dix-neuf heures.", [
      m("Je suis rentre du travail a dix-neuf heures.", "Je suis rentré du travail a dix-neuf heures.", [["auxiliary", "suis", "être"], ["form", "rentre", "rentrer"]]),
      m("du travail a dix-neuf heures.", "du travail a dix-neuf heures.", [["gender", "travail", "masculin"], ["agreement", "heures", "feminine"]]),
    ]],
    ["Elle est partie au travail à vélo.", "Elle est partie au travail en vélo.", [m("partie", "est", [["auxiliary", "être", "est"], ["agreement", "partie", "partie"]]), m("en", "en", [["form", "en", "en"]]), m("au", "au", [["form", "au", "au"]])]],
    ["Hier, j'ai dormi chez un ami après la fête.", "Hier, j'ai dormi chez mon ami après la fête.", [m("ami", "mon", [["gender", "ami", "masculin"], ["agreement", "ami", "masculin"]]), m("après", "après", [["auxiliary", "après", "avoir"]])]],
  ];
  for (const [i, c, ms] of cases) {
    const p = present(i, c, ms);
    assert.ok(p.isClean, `${i}: ${p.cards.map((x) => `${x.wrong} -> ${x.right}`)}`);
    assert.equal(p.corrected, i);
    assert.equal(p.upheld.length, 0);
  }
});

test("rewrite guard rules", () => {
  assert.ok(RewriteGuard.isClipped("ciné", "cinéma", lex));
  assert.ok(!RewriteGuard.isClipped("la", "laquelle", lex));
  assert.ok(RewriteGuard.isRespelling("lisé", "lise"));
  assert.ok(!RewriteGuard.isRespelling("ado", "adolescent"));
  const s1 = "La vitrine est très sale";
  assert.deepEqual(RewriteGuard.head(4, Tokenizer.tokens(s1), s1, lex), { gender: "f", plural: false });
  const s2 = "Les gâteaux semblent bons";
  assert.deepEqual(RewriteGuard.head(3, Tokenizer.tokens(s2), s2, lex), { gender: "m", plural: true });
  const s3 = "Elle s'est levée tôt";
  assert.equal(RewriteGuard.head(3, Tokenizer.tokens(s3), s3, lex), null);
});

test("turning down a wrong article keeps the right auxiliary fix in the same mistake", () => {
  const i = "Hier, j'ai entré dans la salle.";
  const answer = { corrected: "Hier, je suis entré dans le salle.", mistakes: [mk("j'ai entré dans la salle", "auxiliary", [fact("auxiliary", "entrer", "être"), fact("gender", "salle", "masculin")], "je suis entré dans le salle", "")] };
  const { checked, report } = AnswerChecker.check(answer, lex);
  const p = new CheckPresentation(i, checked, report, lex);
  assert.equal(p.corrected, "Hier, je suis entré dans la salle.");
  assert.deepEqual(p.upheld.map((u) => u.words), ["la salle"]);
  assert.deepEqual(p.upheld.map((u) => u.rejected), ["le salle"]);
  assert.deepEqual(p.cards.map((c) => c.wrong), ["j'ai"]);
  assert.deepEqual(p.cards.map((c) => c.right), ["je suis"]);
  assert.deepEqual(p.cards[0].facts.map((f) => f.text), ["entrer takes être in the passé composé"]);
});

test("a modifier noun never hands the article to the verb after it", () => {
  const p = present("La vidéo est drôle.", "Le vidéo est drôle.");
  assert.equal(p.cards.length, 1);
  assert.equal(p.cards[0].facts.length, 0);
  assert.equal(DiffExplainer.explain(["ma"], ["mon"], ["voisine", "sort", "ce"], lex), null);
  assert.equal(DiffExplainer.explain(["la"], ["le"], ["vidéo", "est", "drôle"], lex), null);
  assert.equal(DiffExplainer.explain(["un"], ["une"], ["petite", "fille"], lex), "fille is feminine");
});

test("the source line names the cloud model (presentation half only)", () => {
  const p = p0([mk("la garage", "gender", [fact("gender", "garage", "masculin")], "le garage", "")], "Hier, j'ai entré dans le garage.");
  assert.ok(p.cards.length > 0);
});

test("tokenizer keeps elisions apart", () => {
  assert.deepEqual(Tokenizer.tokens("J’ai vu l'arbre.").map((t) => t.key), ["j'", "ai", "vu", "l'", "arbre"]);
  assert.deepEqual(WordDiff.hunks(["a", "b", "c"], ["a", "x", "y", "c"]), [{ old: { lo: 1, hi: 2 }, new: { lo: 1, hi: 3 } }]);
});
