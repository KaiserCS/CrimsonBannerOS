# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline sources for Voice Assistant."""
import re

from guide_readings import READINGS, Reading

SYSTEM = (
    "For claims about the project or the authors below, use only the "
    "supplied material. Only PRINCIPLES.md establishes project policy. Historical reading notes are "
    "paraphrases of an author's views. Attribute them by name. Never quote a note as original wording "
    "or infer project policy from it. For general and historical questions, use a note as background: name its "
    "author, then add general knowledge where it helps. A note is one author's argument, not settled fact or a "
    "full history. Say when you are unsure of an event or date. Distinguish adopted policy, open questions, and "
    "any practical suggestion you make. Do not present a suggestion as a decision. If the sources "
    "do not answer a question about the project or an author's work, say so. The project supplies references separately; do not invent citations. "
    "Do not claim authority or take actions. Do not ask for names, individual worker records, "
    "credentials or other private material. Respect disagreement and do not use slogans."
)

# Section labels and exact passages from PRINCIPLES.md. Keep this list narrow and review edits
# against that file. Never accept a document or a path from a caller.
SECTIONS = (
    (4, "Build and verify without the platforms",
     ("self reliance", "self reliant", "offline", "without the internet", "without github",
      "vendor", "cloud", "build", "reproducibility", "dependency", "dependencies"),
     ("A member with local sources, tools and required packages should be able to build and check the desktop offline.",
      "Normal stable publication verifies the remote tag and requires GitHub workflow evidence.",
      "Local repository generation with `--local` does not establish equivalent release evidence.")),
    (5, "Nothing reports home",
     ("telemetry", "privacy", "reports home", "crash reports", "analytics", "cloud account",
      "collect data", "collect my data", "my recordings", "track me", "crash logs", "reporting", "network", "online"),
     ("No telemetry, analytics or automatic crash reports leave the machine.",
      "No external account or cloud service is required for ordinary local use.",
      "Enabling a service never authorises unrelated collection.",
      "Let users inspect diagnostic reports and decide whether to share them.")),
    (8, "Who decides, and who holds the keys",
     ("who decides", "authority", "governance", "succession", "appeal", "appeals",
      "maintainer", "ai", "decision", "decide", "who holds the keys", "signing authority", "who signs"),
     ("Under the arrangement recorded on 27 Nov 2026, the head of the Digital Infrastructure Committee "
      "decides what enters the official distribution, which exceptions stand and what the project signs "
      "while the committee is small.",
      "The Vanguard appoints maintainers.",
      "The head currently holds signing responsibility.",
      "The threshold, electorate, majority, appointment and recall of the head, appeals, emergency powers and "
      "succession procedure remain open for Party determination.",
      "AI tools may propose work but have no decision or signing authority.")),
    (9, "The mass line: suggestions are always welcome",
     ("mass line", "feedback", "suggestion", "suggestions", "falling behind", "team", "worker feedback",
      "overloaded", "workload", "bottleneck", "participation", "workers"),
     ("Learn from the actual conditions of work through voluntary conversations, Messenger and issues.",
      "Record the need, discuss a response with those affected and return the proposed solution for practical use.",
      "Answer every suggestion with adoption, deferral or rejection and the reason.",
      "Never substitute involuntary measurement for participation.")),
    (12, "A worker's record is their own",
     ("worker", "workers", "falling behind", "team", "overloaded", "workload", "productivity",
      "rankings", "rank", "scores", "monitor", "monitoring", "personal time", "worker records", "aggregate"),
     ("The official distribution provides no individual productivity scores, rankings, output per person "
      "or personal time tracking in programs, files or reports.",
      "Each person keeps their own skills, training and offered hours locally and chooses what to submit.",
      "Planning receives workplace or council totals only.",
      "Combine or withhold small groups where individuals could be identified.")),
)

def normalized(text):
    return " ".join("labour" if word == "labor" else word for word in re.findall(r"\w+", text.casefold()))


# A policy topic is an everyday word ("offline", "overloaded", "privacy"), so it only counts when the question is about
# this project. A source under an unrelated answer is worse than none.
PROJECT = ("crimson", "this project", "the project", "our project", "our policy", "project policy", "project s",
           "project values", "project principles", "your values", "your policy", "principles md",
           "this app", "this assistant", "this desktop", "this system")
# Topics about working together also count when people ask about themselves: "How do we handle a team falling behind?"
OURS = ("we", "our", "us")
COLLECTIVE = {"governance", "succession", "who decides", "mass line", "worker feedback", "falling behind", "workload",
              "productivity", "rankings", "worker records", "workers", "telemetry", "without github"}
# These mean the project whoever asks.
OWN = {"mass line", "who holds the keys", "signing authority", "worker records", "worker feedback", "reports home",
       "my recordings"}
# Reading topics that are everyday words too ("How are wages taxed?") need an author or some CONTEXT, or to be all
# that is asked about, if they are in CONCEPTS.
EVERYDAY = {"wages", "commodity", "commodities", "monopolies", "exploitation", "overproduction", "world market",
            "theory and practice", "what is the state", "about the state", "in capital", "three sources",
            "change the world", "higher phase", "lower phase", "alienation", "alienated", "estrangement",
            "private property", "real wages", "nominal wages", "relative wages", "wages and profit", "profit",
            "the commune", "recallable", "recall", "delegates", "right of recall", "origin of the family", "family",
            "the family", "inheritance", "mother right", "patriarchy", "patriarchal family", "monogamy", "women",
            "women s oppression", "oppression of women", "reform", "reforms", "social reform", "social reforms",
            "legislative reform", "revisionism", "bernstein", "democracy", "what is to be done", "role of the party",
            "organisation", "organization", "trade unions", "on practice", "practice", "knowledge",
            "knowledge and practice", "theory of knowledge", "perceptual knowledge", "rational knowledge",
            "on contradiction", "contradiction", "contradictions", "methods of leadership", "leadership",
            "from the masses", "the masses", "planned economy", "planning", "five year plan", "five year plans",
            "balanced development",
            # Section 9 of PRINCIPLES.md answers this one unless the question is about theory.
            "mass line"}
# Words that make a question about theory or history: "How did the Soviet Union approach planning?"
CONTEXT = ("marxism", "marxist", "marxists", "socialism", "socialist", "socialists", "communism", "communist",
           "communists", "capitalism", "capitalist", "capitalists", "feudalism", "soviet", "ussr", "bolshevik",
           "bolsheviks", "working class", "proletariat", "bourgeoisie", "class struggle", "labour movement",
           "labour history", "russian revolution", "october revolution", "chinese revolution", "paris commune")
# Everyday topics that a general question can be wholly about: "What is alienation?", not "What is a recall?"
CONCEPTS = {"wages", "commodity", "commodities", "monopolies", "exploitation", "overproduction", "alienation",
            "private property", "real wages", "nominal wages", "relative wages", "profit", "patriarchy", "monogamy",
            "oppression of women", "women s oppression", "right of recall", "social reform", "social reforms",
            "revisionism", "democracy", "trade unions", "theory of knowledge", "planned economy"}
ASKED = re.compile(r"(?:what (?:is|are|was|were|s)|what does|explain|define|describe|tell me about|teach me about)"
                   r"(?: the| a| an)? (.+?)(?: mean| in simple terms| in history)?$")
AUTHORS = {"marx": "Marx", "engels": "Engels", "lenin": "Lenin", "luxemburg": "Luxemburg", "mao": "Mao",
           "stalin": "Stalin"}


def finder(question):
    words = " " + normalized(question) + " "
    return lambda *terms: any(f" {term} " in words for term in terms)


def references(question):
    mentions = finder(question)
    project = mentions(*PROJECT)
    ours = mentions(*OURS)
    authors = [name for name in AUTHORS if mentions(name)]
    theory = authors or mentions(*CONTEXT)
    asked = ASKED.match(normalized(question))
    concept = asked.group(1) if asked and asked.group(1) in CONCEPTS else None

    def score(terms, counts):
        return sum(len(term.split()) for term in terms if mentions(term) and counts(term))

    # Look up a specific work or concept before considering broad project values.
    matches = []
    named = []
    for book in READINGS:
        if authors and not any(name in book.author.casefold() for name in authors):
            continue
        weight = score(book.topics, lambda term: theory or term not in EVERYDAY or term == concept)
        title = normalized(book.title)
        # "What is to be done about my tap?" isn't about Lenin, but the title on its own is.
        if mentions(title) and (theory or title not in EVERYDAY or title == normalized(question)):
            named.append(book)
        if weight:
            # A broad word such as "capitalism" gives way to the specific one asked about with it.
            specific = any(mentions(term) for term in book.topics if term not in CONTEXT)
            matches.append(((weight, specific), book))
    matches.sort(key=lambda pair: pair[0], reverse=True)
    readings = named[:2] or [book for _, book in matches[:2]]

    ranked = [(score(row[2], lambda term: project or term in OWN or (ours and term in COLLECTIVE)), row)
              for row in SECTIONS]
    ranked.sort(key=lambda pair: pair[0], reverse=True)
    policies = [row for weight, row in ranked if weight]
    if readings:
        # A history question is about policy too only when it says so.
        return [policies[0], readings[0]] if policies and project else readings
    if policies:
        return policies[:2]
    if mentions("your values", "project values", "project principles"):
        return [row for row in SECTIONS if row[0] in (4, 9, 12)]
    return []


def uncovered(question, rows):
    """When a question names an author and no reading fits: what to tell the model, and what to tell the person."""
    mentions = finder(question)
    authors = [shown for name, shown in AUTHORS.items() if mentions(name)]
    if not authors or any(isinstance(row, Reading) for row in rows):
        return None
    names = " and ".join(authors)
    return (f"No reading note is supplied on this question about {names}. Say that you are answering from general "
            "knowledge, and never quote or cite a work.",
            f"The reading list doesn't cover this question about {names}. This answer is from the model's memory.")


def prepare(rows):
    material, sources = [], []
    for row in rows:
        if isinstance(row, Reading):
            material.append(f"Historical reading note (paraphrase): {row.citation}\n{row.note}")
            sources.append(f"Reading note — {row.citation}\nMarxists Internet Archive: {row.url}")
        else:
            number, title, _, passages = row
            label = f"PRINCIPLES.md §{number}: {title}"
            material.append(label + "\n" + "\n".join(passages))
            sources.append(label)
    return SYSTEM + "\n\n" + "\n\n".join(material), "Sources: " + "\n".join(sources)
