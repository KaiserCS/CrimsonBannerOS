# SPDX-License-Identifier: GPL-3.0-or-later
"""Original reading notes on selected works hosted by the Marxists Internet Archive.

Dates identify the works, not necessarily publication or translation dates.
Each note must be checkable at the specified location. No runtime web access.
"""
from typing import NamedTuple


class Reading(NamedTuple):
    author: str
    title: str
    year: int
    section: str
    path: str
    topics: tuple
    note: str

    @property
    def citation(self):
        return f"{self.author}, {self.title} ({self.year}), {self.section}"

    @property
    def url(self):
        return "https://www.marxists.org/archive/" + self.path


READINGS = (
    Reading("Karl Marx", "Theses on Feuerbach", 1845, "II, III and XI",
            "marx/works/1845/theses/theses.htm",
            ("feuerbach", "praxis", "theory and practice", "change the world", "thesis eleven"),
            "Marx treats practical activity as a test of ideas. People change the conditions that shape "
            "them and in doing so change themselves. The final thesis asks what role philosophy can play "
            "in changing the world it interprets."),
    Reading("Friedrich Engels", "The Principles of Communism", 1847, "questions 1–3",
            "marx/works/1847/11/prin-com.htm",
            ("principles of communism", "communism", "proletariat", "proletarians", "working class"),
            "Engels defines communism through the conditions for the emancipation of the proletariat. "
            "He identifies this class by its reliance on selling its labour for a living. Poverty has a "
            "longer history than this particular way of earning a livelihood."),
    Reading("Karl Marx and Friedrich Engels", "Manifesto of the Communist Party", 1848, "chapter I",
            "marx/works/1848/communist-manifesto/ch01.htm",
            ("communist manifesto", "manifesto of the communist party", "bourgeoisie", "proletariat",
             "class struggle", "class struggles", "class conflict", "world market", "capitalism"),
            "Marx and Engels interpret recorded history through conflicts between classes. They trace "
            "how expanding markets and modern industry strengthened the bourgeoisie, the owners of "
            "capital, while creating a growing class of wage workers, the proletariat. They see these "
            "classes as the main opposing forces of their time."),
    Reading("Karl Marx", "A Contribution to the Critique of Political Economy", 1859, "preface",
            "marx/works/1859/critique-pol-economy/preface.htm",
            ("historical materialism", "materialist conception of history", "relations of production",
             "productive forces", "forces of production", "mode of production", "superstructure",
             "critique of political economy", "social consciousness"),
            "For Marx, the relations people enter into while producing their livelihood form the economic "
            "basis of legal and political institutions. As productive capacities develop, existing property "
            "relations can come to obstruct them. Marx connects this conflict to periods of social change."),
    Reading("Karl Marx", "Value, Price and Profit", 1865, "sections VII–IX",
            "marx/works/1865/value-price-profit/ch02.htm",
            ("value price and profit", "surplus value", "surplus labour", "labour power", "wage labour",
             "wages", "unpaid labour", "exploitation", "capitalist exploitation"),
            "Marx distinguishes the capacity to work, which the employer buys for a time, from the work "
            "performed. Part of the working day replaces the value of that capacity. Work beyond that "
            "point creates surplus value for the capitalist. Paying a wage for the day can obscure the "
            "division between necessary and surplus labour."),
    Reading("Karl Marx", "Capital, Volume I", 1867, "chapter 1, sections 1 and 4",
            "marx/works/1867-c1/ch01.htm",
            ("das kapital", "marx s capital", "capital volume", "in capital", "what is capital about", "commodity", "commodities",
             "use value", "exchange value", "socially necessary labour", "labour theory of value",
             "commodity fetishism", "fetishism of commodities"),
            "Marx calls a good's usefulness its use value. Exchange value expresses a ratio in which "
            "goods exchange. He relates the magnitude of value to the labour time normally needed with "
            "prevailing techniques and average skill and intensity. Commodity fetishism describes how "
            "social relations among producers appear as properties of things they exchange."),
    Reading("Karl Marx", "Critique of the Gotha Programme", 1875, "part I, point 3",
            "marx/works/1875/gotha/ch01.htm",
            ("gotha", "communism", "from each according to", "to each according to", "distribution according to need",
             "higher phase", "lower phase", "first phase of communism", "phases of communism", "common funds"),
            "Marx sets aside resources for replacing equipment, reserves and shared services before "
            "individual consumption. In an early phase of communist society, distribution according to "
            "labour contributed can leave people with unequal needs unequally provided for. He associates "
            "a later phase with contributing according to ability and receiving according to need."),
    Reading("Friedrich Engels", "Socialism: Utopian and Scientific", 1880, "chapter III",
            "marx/works/1880/soc-utop/ch03.htm",
            ("scientific socialism", "utopian and scientific", "socialism", "socialized production",
             "socialised production", "capitalist appropriation", "planned production", "economic planning",
             "overproduction", "historical materialism"),
            "Engels describes a tension between collective production in industry and private control "
            "over its products. He links competition among firms to recurrent crises of overproduction. "
            "He envisages producers jointly directing production through a social plan."),
    Reading("V. I. Lenin", "The Three Sources and Three Component Parts of Marxism", 1913, "introduction and I–III",
            "lenin/works/1913/mar/x01.htm",
            ("three sources", "component parts of marxism", "marxism", "dialectical materialism",
             "marxist theory", "marxist leninist", "dialectics", "surplus value"),
            "Lenin traces Marxism to German philosophy, English political economy and French socialism. "
            "He takes nature to exist independently of us and describes dialectics as the study of development. "
            "He applies this outlook to changes in society, explains surplus value through "
            "the division of the working day, and describes class struggle as a way to understand the "
            "political forces behind social reforms."),
    Reading("V. I. Lenin", "Imperialism, the Highest Stage of Capitalism", 1916, "chapter VII",
            "lenin/works/1916/imp-hsc/ch07.htm",
            ("imperialism", "finance capital", "export of capital", "monopoly capitalism", "monopolies"),
            "Lenin describes imperialism through five connected features. Concentration gives monopolies "
            "a decisive role. Banking and industrial capital combine into finance capital. Capital exports "
            "gain importance, international business alliances divide markets, and major powers have "
            "divided the world's territory. He argues that competition persists alongside monopoly."),
    Reading("V. I. Lenin", "The State and Revolution", 1917, "chapter I, sections 1–2",
            "lenin/works/1917/staterev/ch01.htm",
            ("state and revolution", "role of the state", "what is the state", "origin of the state",
             "class antagonisms", "class rule", "theory of the state", "lenin on the state", "about the state"),
            "In his reading of Engels, Lenin connects the rise of the state to conflicts between classes "
            "that society cannot reconcile. He describes a public power separate from the population, "
            "including permanent armed bodies and prisons, and interprets it as an instrument of class rule."),
)
