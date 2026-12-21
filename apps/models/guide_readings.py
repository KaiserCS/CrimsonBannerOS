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
    path: str  # from the site root: /archive/ or /reference/archive/
    topics: tuple
    note: str

    @property
    def citation(self):
        return f"{self.author}, {self.title} ({self.year}), {self.section}"

    @property
    def url(self):
        return "https://www.marxists.org/" + self.path


READINGS = (
    Reading("Karl Marx", "Economic and Philosophic Manuscripts", 1844,
            "first manuscript, “Estranged Labour”",
            "archive/marx/works/1844/manuscripts/labour.htm",
            ("economic and philosophical manuscripts", "1844 manuscripts", "paris manuscripts", "alienation",
             "alienated", "alienated labour", "estranged labour", "estrangement", "species being", "private property"),
            "Marx argues that wage workers face what they make as something alien, with power over them. Work "
            "itself becomes forced, a means to live rather than a free activity. This also separates people "
            "from their shared human nature and from one another. He treats private property as first the "
            "result of alienated labour, and later also a means by which it continues."),
    Reading("Karl Marx", "Theses on Feuerbach", 1845, "II, III and XI",
            "archive/marx/works/1845/theses/theses.htm",
            ("feuerbach", "praxis", "theory and practice", "change the world", "thesis eleven"),
            "Marx treats practical activity as a test of ideas. People change the conditions that shape "
            "them and in doing so change themselves. The final thesis says philosophers have only interpreted "
            "the world, and that what matters is changing it."),
    Reading("Friedrich Engels", "The Principles of Communism", 1847, "questions 1–3",
            "archive/marx/works/1847/11/prin-com.htm",
            ("principles of communism", "communism", "proletariat", "proletarians", "working class"),
            "Engels defines communism through the conditions for the emancipation of the proletariat. "
            "He identifies this class by its reliance on selling its labour for a living. Poverty has a "
            "longer history than this particular way of earning a livelihood."),
    Reading("Karl Marx", "Wage Labour and Capital", 1847, "“Relation of Wage-Labour to Capital”",
            "archive/marx/works/1847/wage-labour/ch06.htm",
            ("wage labour", "wages", "real wages", "nominal wages", "relative wages", "wages and profit", "profit"),
            "Marx argues that capital and wage labour each presuppose the other, so workers depend on capital "
            "for as long as they remain wage workers. He separates nominal wages, the money received, from "
            "real wages, the goods it buys. Relative wages compare labour's share of the new value it creates "
            "with capital's share. Workers' comforts can grow while they fall further behind capitalists."),
    Reading("Karl Marx and Friedrich Engels", "Manifesto of the Communist Party", 1848, "chapter I",
            "archive/marx/works/1848/communist-manifesto/ch01.htm",
            ("communist manifesto", "manifesto of the communist party", "bourgeoisie", "proletariat",
             "class struggle", "class struggles", "class conflict", "world market", "capitalism"),
            "Marx and Engels interpret recorded history through conflicts between classes. They trace "
            "how expanding markets and modern industry strengthened the bourgeoisie, the owners of "
            "capital, while creating a growing class of wage workers, the proletariat. They see these "
            "classes as the main opposing forces of their time."),
    Reading("Karl Marx", "A Contribution to the Critique of Political Economy", 1859, "preface",
            "archive/marx/works/1859/critique-pol-economy/preface.htm",
            ("historical materialism", "materialist conception of history", "relations of production",
             "productive forces", "forces of production", "mode of production", "superstructure",
             "critique of political economy", "social consciousness"),
            "For Marx, the relations people enter into while producing their livelihood form the economic "
            "basis of legal and political institutions. As productive capacities develop, existing property "
            "relations can come to obstruct them. Marx connects this conflict to periods of social change."),
    Reading("Karl Marx", "Value, Price and Profit", 1865, "sections VII–IX",
            "archive/marx/works/1865/value-price-profit/ch02.htm",
            ("value price and profit", "surplus value", "surplus labour", "labour power", "wage labour",
             "wages", "unpaid labour", "exploitation", "capitalist exploitation"),
            "Marx distinguishes the capacity to work, which the employer buys for a time, from the work "
            "performed. Part of the working day replaces the value of that capacity. Work beyond that "
            "point creates surplus value for the capitalist. Paying a wage for the day can obscure the "
            "division between necessary and surplus labour."),
    Reading("Karl Marx", "Capital, Volume I", 1867, "chapter 1, sections 1 and 4",
            "archive/marx/works/1867-c1/ch01.htm",
            ("das kapital", "marx s capital", "capital volume", "in capital", "what is capital about", "commodity", "commodities",
             "use value", "exchange value", "socially necessary labour", "labour theory of value",
             "commodity fetishism", "fetishism of commodities"),
            "Marx calls a good's usefulness its use value. Exchange value expresses a ratio in which "
            "goods exchange. He relates the magnitude of value to the labour time normally needed with "
            "prevailing techniques and average skill and intensity. Commodity fetishism describes how "
            "social relations among producers appear as properties of things they exchange."),
    Reading("Karl Marx", "The Civil War in France", 1871, "third address, “The Paris Commune”",
            "archive/marx/works/1871/civil-war-france/ch05.htm",
            ("paris commune", "the commune", "recallable delegates", "recallable", "recall", "delegates",
             "right of recall", "working class government", "self government of the producers"),
            "Marx describes the Paris Commune as a working-class government. Its councillors were elected by "
            "universal suffrage and could be recalled. Officials were also revocable, and "
            "public service was paid at workers' wages. Its outline for France had local assemblies send "
            "delegates bound by their voters' instructions. He argues that workers cannot simply take over "
            "the existing state machinery."),
    Reading("Karl Marx", "Critique of the Gotha Programme", 1875, "part I, point 3",
            "archive/marx/works/1875/gotha/ch01.htm",
            ("gotha", "communism", "from each according to", "to each according to", "distribution according to need",
             "higher phase", "lower phase", "first phase of communism", "phases of communism", "common funds"),
            "Marx sets aside resources for replacing equipment, reserves and shared services before "
            "individual consumption. In an early phase of communist society, distribution according to "
            "labour contributed can leave people with unequal needs unequally provided for. He associates "
            "a later phase with contributing according to ability and receiving according to need."),
    Reading("Friedrich Engels", "Socialism: Utopian and Scientific", 1880, "chapter III",
            "archive/marx/works/1880/soc-utop/ch03.htm",
            ("scientific socialism", "utopian and scientific", "socialism", "socialized production",
             "socialised production", "capitalist appropriation", "planned production", "economic planning",
             "overproduction", "historical materialism"),
            "Engels describes a tension between collective production in industry and private control "
            "over its products. He links competition among firms to recurrent crises of overproduction. "
            "He envisages producers jointly directing production through a social plan."),
    Reading("Friedrich Engels", "The Origin of the Family, Private Property and the State", 1884,
            "chapter II, part 3, “The Pairing Family”",
            "archive/marx/works/1884/origin-family/ch02c.htm",
            ("origin of the family", "family", "the family", "private property", "inheritance", "mother right",
             "patriarchy", "patriarchal family", "monogamy", "women", "women s oppression", "oppression of women"),
            "Drawing on the anthropology of his time, Engels links women's subordination to the growth of "
            "private wealth. He argues that as herds and slaves became family property held by men, descent "
            "through the mother was replaced so that children could inherit from their fathers. He calls "
            "this a historic defeat for women, and sees the patriarchal family as its early result."),
    Reading("Rosa Luxemburg", "Reform or Revolution", 1899, "chapter VIII",
            "archive/luxemburg/1900/reform-revolution/ch08.htm",
            ("reformism", "reform", "reforms", "social reform", "social reforms", "legislative reform", "revisionism",
             "bernstein", "conquest of political power", "democracy"),
            "Against Eduard Bernstein, Luxemburg argues that choosing legal reform instead of winning "
            "political power leads to a different goal, a modified capitalism, rather than a slower road to "
            "socialism. Wage labour rests on economic relations that laws did not create and cannot abolish "
            "within capitalism. She still considers democracy indispensable, because workers become aware of "
            "their interests by using and defending democratic rights."),
    Reading("V. I. Lenin", "What Is to Be Done?", 1902, "chapter IV, section C",
            "archive/lenin/works/1901/witbd/iv.htm",
            ("professional revolutionaries", "organisation of revolutionaries", "organization of revolutionaries",
             "revolutionary organisation", "revolutionary organization", "revolutionary party", "role of the party",
             "organisation", "organization", "trade unions"),
            "Lenin separates two kinds of organisation. Trade unions should be broad and as public as "
            "conditions allow. A revolutionary organisation should be smaller, made up mainly of people "
            "trained for the work, whether workers or students, and able to keep continuity. His case for "
            "secrecy refers to Russia under the autocracy, where police broke up open organisations."),
    Reading("V. I. Lenin", "The Three Sources and Three Component Parts of Marxism", 1913, "introduction and I–III",
            "archive/lenin/works/1913/mar/x01.htm",
            ("three sources", "component parts of marxism", "marxism", "dialectical materialism",
             "marxist theory", "marxist leninist", "dialectics", "surplus value"),
            "Lenin traces Marxism to German philosophy, English political economy and French socialism. "
            "He takes nature to exist independently of us and describes dialectics as the study of development. "
            "He applies this outlook to changes in society, explains surplus value through "
            "the division of the working day, and presents class struggle as the driving force of historical "
            "development. People are deceived in politics, he argues, until they look for the class interests "
            "behind declarations and promises."),
    Reading("V. I. Lenin", "Imperialism, the Highest Stage of Capitalism", 1916, "chapter VII",
            "archive/lenin/works/1916/imp-hsc/ch07.htm",
            ("imperialism", "finance capital", "export of capital", "monopoly capitalism", "monopolies"),
            "Lenin describes imperialism through five connected features. Concentration gives monopolies "
            "a decisive role. Banking and industrial capital combine into finance capital. Capital exports "
            "gain importance, international business alliances divide markets, and major powers have "
            "divided the world's territory. He argues that competition persists alongside monopoly."),
    Reading("V. I. Lenin", "The State and Revolution", 1917, "chapter I, sections 1–2",
            "archive/lenin/works/1917/staterev/ch01.htm",
            ("state and revolution", "role of the state", "what is the state", "origin of the state",
             "class antagonisms", "class rule", "theory of the state", "lenin on the state", "about the state"),
            "In his reading of Engels, Lenin connects the rise of the state to conflicts between classes "
            "that society cannot reconcile. He describes a public power separate from the population, "
            "including permanent armed bodies and prisons, and interprets it as an instrument of class rule."),
    Reading("Mao Zedong", "On Practice", 1937, "paragraphs 5–8 and conclusion",
            "reference/archive/mao/selected-works/volume-1/mswv1_16.htm",
            ("practice", "knowledge", "theory and practice", "knowledge and practice", "theory of knowledge",
             "perceptual knowledge", "rational knowledge"),
            "Mao holds that social practice, including production, class struggle and scientific experiment, "
            "is the test of whether knowledge is true. Knowledge starts with impressions of separate things, "
            "then develops into concepts that grasp how they are connected. Those ideas must return to "
            "practice to be tested and developed, in a cycle that keeps repeating at a higher level."),
    Reading("Mao Zedong", "On Contradiction", 1937, "section IV",
            "reference/archive/mao/selected-works/volume-1/mswv1_17.htm",
            ("contradiction", "contradictions", "principal contradiction", "dialectics", "dialectical materialism"),
            "Mao argues that a complex process contains many contradictions, but at each stage one is "
            "principal and shapes the others. Within a contradiction one side is dominant, and this mainly "
            "determines the nature of the thing. Both can change as conditions change. He therefore advises "
            "finding the principal contradiction first, without treating all of them as equal."),
    Reading("Mao Zedong", "Some Questions Concerning Methods of Leadership", 1943, "points 2 and 4",
            "reference/archive/mao/selected-works/volume-3/mswv3_13.htm",
            ("mass line", "methods of leadership", "leadership", "from the masses to the masses", "from the masses",
             "the masses"),
            "Mao describes leadership as a repeated exchange with the masses. Leaders gather people's "
            "scattered ideas, study and organise them, then take them back and explain them until people adopt "
            "them and test them in action. The results begin the next round. He also asks leaders to "
            "combine general calls with direct work in a few places, so that they learn from experience."),
    Reading("J. V. Stalin", "Economic Problems of Socialism in the USSR", 1951, "remarks, section 3",
            "reference/archive/stalin/works/1951/economic-problems/ch04.htm",
            ("economic problems of socialism", "law of value", "economic planning", "planned economy", "planning",
             "soviet economy", "soviet planning",
             "five year plan", "five year plans", "balanced development"),
            "Stalin argues that the law of value still operated in the Soviet economy, mainly in the exchange "
            "of consumer goods, and that planners had to account for costs and prices. He denies that it "
            "regulated how labour was divided among industries. He attributes that limit to social ownership "
            "and planned, balanced development, and expects the law to disappear along with commodity production."),
)
