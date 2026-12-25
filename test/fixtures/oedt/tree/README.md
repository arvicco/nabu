---
license: cc-by-sa-4.0
task_categories:
- token-classification
size_categories:
- 10K<n<100K
---
# Dataset Card for Dataset Name

This is a 55,000 word UD treebank of Old English. The text and the initial annotation have been retrieved from Martín Arista, Javier (ed.), et al. 2023. ParCorOEv3 [www.nerthusproject.com]. The treebank comprises a UD-adapted version of ParCor (30k) and the revised dataset of Domínguez Barragán, S. 2024. Universal Dependencies of Old English. PhD Dissertation, University of La Rioja (25K).

### Dataset Description

This treebank contains 68,689 lines that annotate around 55,000 Old English words.

The texts and the initial annotation have been retrieved from Martín Arista, Javier (ed.), Sara Domínguez Barragán, Luisa Fidalgo Allo, Laura García Fernández, Yosra Hamdoun Bghiyel, Miguel Lacalle Palacios, Raquel Mateo Mendaza, Carmen Novo Urraca, Ana Elvira Ojanguren López, Esaúl Ruíz Narbona, Roberto Torre Alonso & Raquel Vea Escarza. 2023. ParCorOEv3. An open access annotated parallel corpus Old English-English. Nerthus Project, Universidad de La Rioja, www.nerthusproject.com. The choice of texts, which includes both vernacular prose (chronicles, homilies, religious and legal texts) and Latin translations (the Gospel) include Orosius (OROS), St. Mark’s Gospel (MARK), Ælfric ́s Catholic Homilies I (ÆHOM1), The Anglo-Saxon Chronicle A (ASCA), and the Laws (LAWS). The treebank is a revised and expanded version of the manual annotation carried out for assessing the performance of a computational model based on a Natural Langauge Processing library, which was the main aim of Domínguez Barragán, S. 2024. Universal Dependencies of Old English. Automatic Parsing with a Computational Model of Language. PhD Dissertation, Department of Modern Languages, University of La Rioja. Supervised by J. Martín Arista and A. E. Ojanguren López.

- **Curated by:** Martín Arista, Javier (ed), Sara Domínguez Barragán, Luisa Fidalgo Allo, Laura García Fernández, Yosra Hamdoun Bghiyel, Miguel Lacalle Palacios, Raquel Mateo Mendaza, Carmen Novo Urraca, Ana Elvira Ojanguren López, Esaúl Ruiz Narbona, Roberto Torre Alonso, Raquel Vea Escarza.
- **Funded by [optional]:** Grant PID2020-119200GB-100 funded by MICIU/AEI/ 10.13039/501100011033.
- **Language(s) (NLP):** Old English
- **License:** CC BY-SA 4.0

### Dataset Sources [optional]

- **Repository:** [More Information Needed]
- **Paper:** Martín Arista, Javier (ed.), Sara Domínguez Barragán, Luisa Fidalgo Allo, Laura García Fernández, Yosra Hamdoun Bghiyel, Miguel Lacalle Palacios, Raquel Mateo Mendaza, Carmen Novo Urraca, Ana Elvira Ojanguren López, Esaúl Ruíz Narbona, Roberto Torre Alonso & Raquel Vea Escarza. 2023. ParCorOEv3. An open access annotated parallel corpus Old English-English. Nerthus Project, Universidad de La Rioja, www.nerthusproject.com

### Direct Use

Token Classification following the Universal Dependencies principles.

## Dataset Structure

The dataset was divided into a training set (25,000 words) and randomly selected test and dev sets comprising 15,000 words.

## Dataset Creation

### Source Data

The choice of texts, which includes both vernacular prose (chronicles, homilies, religious and legal texts) and Latin translations (the Gospel) include Orosius (OROS), St. Mark’s Gospel (MARK), Ælfric ́s Catholic Homilies I (ÆHOM1), The Anglo-Saxon Chronicle A (ASCA), and the Laws (LAWS). The treebank is a revised and expanded version of the manual annotation carried out for assessing the performance of a computational model based on a Natural Langauge Processing library, which was the main aim of Domínguez Barragán, S. 2024. Universal Dependencies of Old English. Automatic Parsing with a Computational Model of Language. PhD Dissertation, Department of Modern Languages, University of La Rioja. Supervised by J. Martín Arista and A. E. Ojanguren López.

### Annotations

#### Annotation process

Apart from addressing some local issues, the revised treebank does not consider multi-word tokens. Contractions with the negative word ne attached to pronouns, verbs and adverbs are dealt with by means of Polarity=Neg, marked in the FEATS column. The lemma list is based on Martín Arista, J. et al. 2011. Nerthus. A lexical database of Old English. The initial headword list 2007-2009. Working Papers in Early English Lexicology and Lexicography 1. Nerthus Project. Universidad de La Rioja. Comment lines include a translation into Present-Day English, as can be seen in the example.

global.columns ID FORM LEMMA UPOSTAG XPOSTAG FEATS HEAD DEPREL DEPS MISC
# sent_id = LAWSAF.001.11(5).001.
	# text = Gif borenran wifmen ðis gelimpe, weaxe sio bot be ðam were.
		# text_en = If this outrage is done to a woman of higher birth, the compensation to be paid shall increase according to the wergeld.
			1	Gif	gif (CONJ)	SCONJ	subordinating conjunction	Uninflected=Yes	5	mark	_	_
			2	borenran	beran(ge)	ADJ	adjective	Tense=Past|Uninflected=Yes|VerbForm=Part|Case=Dat|Gender=Masc|Number=Sing	3	amod	_	_
			3	wifmen	wīfmann	NOUN	common noun	Case=Dat|Gender=Masc|Number=Sing	5	orphan	_	_
			4	ðis	ðes-ðēos-ðis (DEM)	DET	demonstrative	Case=Nom|Gender=Neut|Number=Sing|PronType=Dem	5	det	_	_
			5	gelimpe	gelimp 	NOUN	common noun	Case=Nom|Gender=Neut|Number=Sing	7	advcl	_	SpaceAfter=No
			6	,	,	PUNCT	punctuation	Uninflected=Yes	5	punct	_	_
			7	weaxe	weaxan(ge)	VERB	main verb	Mood=Sub|Number=Sing|Tense=Pres|VerbForm=Fin	0	root	_	_
			8	sio	se-sēo-ðæt (DEM)	DET	demonstrative-article	Case=Nom|Gender=Fem|Number=Sing|PronType=DemArt	9	det	_	_
			9	bot	bōt 	NOUN	common noun	Case=Nom|Gender=Fem|Number=Sing	7	nsubj	_	_
			10	be	be (PREP)	ADP	adposition	Uninflected=Yes	12	case	_	_
			11	ðam	se-sēo-ðæt (DEM)	DET	demonstrative-article	Case=Dat|Gender=Masc|Number=Sing|PronType=DemArt	12	det	_	_
			12	were	wer ‘the legal money-equivalent of a person’s life, a man’s legal value’	NOUN	common noun	Case=Dat|Gender=Masc|Number=Sing	7	obl	_	SpaceAfter=No
			13	.	.	PUNCT	punctuation	Uninflected=Yes	7	punct	_	_

## Future releases
The annotation process will be extended to include all the texts in ParCorOEv3, which contains around 300,000 words. This represents approximately one tenth of the written records of Old English. In its present state, ParCorOEv3 is comprised of 303,342 records corresponding to the following prose texts: ÆHOM (37,135 records), APOL (6,579), ASCA (15,602), ASCE (25,431), BERU (20,376), BOET (23,972), CHAR (25,887), HERB (10,863), LACN (8,901), LAWS (25,016), LEEC (11,883), MARK (12,031), MART (24,355), OROS (27,874), QUAD (4,337), SOLI (15,535) and WILL (7,565).


## Citation
Martín Arista, Javier (ed.), et al. 2023. ParCorOEv3 [www.nerthusproject.com]


## Dataset Card Authors

Contributors: Martín Arista, Javier; Metola, Dario

## Dataset Card Contact

Contact: javier.martin@unirioja.es