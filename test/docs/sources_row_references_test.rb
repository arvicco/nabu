# frozen_string_literal: true

require_relative "../test_helper"
require "uri"

# Every source configuration opens with a pointer to its row of the
# sources table (`# 02-sources row N`). Rows are numbered by hand and
# configurations are often cut from a neighbour's, so the pointer drifts
# one or two rows off without anyone noticing. This guard reads each
# pointer and asserts the row it names is about that source: the row's
# name cell carries the slug, the Wikisource host (`xx.wikisource`), the
# kaikki.org language the adapter fetches, or the distinctive word
# listed below for rows that name their source in other words.
class SourcesRowReferencesTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # slug → a string the row's name cell carries, for rows whose name
  # does not contain the slug itself. A new configuration whose row names
  # it in other words adds its line here.
  NEEDLES = {
    "africa-pd" => "PD African-languages reference shelf",
    "analecta-hymnica" => "Analecta Hymnica Medii Aevi",
    "arak29-bible" => "Classical Armenian Bible [1895 Constantinople]",
    "archiv-slav-phil" => "Archiv für slavische Philologie",
    "baley-manuscripts" => "Baley excavated-manuscript alignments",
    "bdrc-transcriptions" => "BDRC Tibetan transcriptions",
    "betamasaheft-manuscripts" => "Beta maṣāḥǝft Manuscripts",
    "betamasaheft-works" => "Beta maṣāḥǝft Works",
    "bl-syriac-manuscripts" => "Syriac Manuscripts in the British Library",
    "blbooks" => "British Library",
    "bu-ajami" => "African Ajami Library",
    "calfa-inscriptions" => "Corpus Inscriptionum Armenicarum",
    "calfa-lexicon" => "Calfa",
    "ceipp-rongorongo" => "CEIPP rongorongo corpus",
    "cherokee-nt" => "The Cherokee New Testament",
    "ciham-fabliaux" => "CIHAM-HTR Fabliaux",
    "ciham-liber" => "CIHAM-HTR Liber",
    "cllg-freed" => "CLLG Freed Corpus",
    "cllg-sc" => "CLLG Sources Chrétiennes",
    "corpus-coranicum-manuscripts" => "Qurʾān manuscript transcriptions",
    "corpus-coranicum-variants" => "the variant readings of the Qurʾān",
    "delpher-newspapers" => "Delpher open newspaper archive",
    "dharma-mdt" => "DHARMA text metadata",
    "dicta-bavli" => "Dicta",
    "digar-corpora" => "DIGAR corpus",
    "digital-mishnah" => "Digital Mishnah — the witnesses",
    "digital-mishnah-tosefta" => "Digital Mishnah — the Tosefta",
    "dtucph-sp" => "The CACCHT Samaritan Pentateuch",
    "e84000" => "84000",
    "ebible-pacific" => "eBible.org Pacific Bibles",
    "ecg" => "Epigraphic Corpus of Georgia",
    "elizabeth-bible" => "The Elizabeth Bible",
    "etcbc-syriac" => "ETCBC Syriac Corpus",
    "etcbc-syrnt" => "ETCBC SyrNT",
    "etcbc-targum" => "ETCBC Targum Corpus",
    "etruscan-loans" => "Etruscan → Latin curated loans",
    "fsv-lexica" => "Språkbanken Old Swedish dictionaries",
    "gams-zrcalo" => "Zrcalo člověčaskago spasenja",
    "grand-tour" => "Grand Tour digital",
    "guaman-poma" => "Guaman Poma",
    "hab-edoc" => "HAB edoc",
    "haga-jinmei" => "Haga Jinmei Dictionary Dataset",
    "hmml-reading-room" => "vHMML Reading Room",
    "hrcak-marulana" => "Hrčak",
    "htromance-french" => "HTRomance — medieval French",
    "htromance-italian" => "HTRomance — medieval Italian",
    "htromance-latin" => "HTRomance — medieval Latin",
    "htromance-spain" => "HTRomance — medieval Iberian",
    "ibsen-skrifter" => "Henrik Ibsens skrifter",
    "itkc-catalog" => "ITKC 한국고전종합DB 서지 catalog",
    "jaschke-1881" => "Jäschke, A Tibetan-English Dictionary",
    "josephus-latin" => "The Latin Josephus",
    "lane-lexicon" => "Lane's Arabic-English Lexicon",
    "lexicon-itant" => "Lexicon ItAnt",
    "lnb-newspapers" => "Baltic German newspapers",
    "lotsawa-house" => "Lotsawa House",
    "manx-texts" => "Manx texts",
    "mdz-protestant" => "MDZ",
    "mnc-wikisource" => "Multilingual Wikisource",
    "mongolic-pd" => "PD Manchu–Mongolic–Oirat reference shelf",
    "monlam-lexicon" => "Monlam Tibetan headword lists",
    "ninjal-textdb" => "NINJAL Text Data Sets",
    "nivkh-corpus" => "the Nivkh corpus",
    "nrich-geumseokmun" => "한국금석문",
    "nysvenska" => "Språkbanken Text",
    "nytud-uralic" => "Research Institute for Linguistics, Budapest",
    "oic-htr" => "OICEN corpus",
    "old-serbian-diac" => "UD_Old_Serbian-DiaC",
    "ottoman-ocr" => "OttomanOCR-search",
    "paths-colophons" => "PAThs colophons",
    "pgp-geniza" => "Princeton Geniza Project",
    "pleias-french-books" => "French Public Domain Books",
    "quranic-corpus" => "Quranic Arabic Corpus",
    "rkts-kanjur" => "rKTs Kanjur e-texts",
    "rp-byzantine" => "Robinson–Pierpont Byzantine Majority Text",
    "saga-corpus" => "The Saga Corpus",
    "shiratori-shm" => "Shiratori Kurakichi, 音訳蒙文元朝秘史",
    "sii-clean" => "South Indian Inscriptions",
    "slavistics-pd" => "PD Slavistics reference shelf",
    "socinian-letters" => "Die sozinianischen Briefwechsel",
    "stationers-register" => "Stationers' Register Online",
    "suda-translations" => "Suda On Line",
    "syriac-htr-gt" => "Syriac HTR ground truth",
    "tipitaka-lk" => "tipitaka.lk",
    "titus-bactrian" => "TITUS Bactrian Corpus",
    "titus-khotanese" => "TITUS Corpus of Khotanese Saka Texts",
    "titus-manichaica" => "TITUS Manichaica",
    "titus-old-albanian" => "TITUS Old Albanian Texts",
    "titus-old-church-slavonic" => "TITUS Old Church Slavonic Texts",
    "titus-old-frisian" => "TITUS Old Frisian Texts",
    "titus-old-lithuanian" => "TITUS Old Lithuanian Texts",
    "titus-old-prussian" => "TITUS Old Prussian Corpus",
    "titus-osco-umbrian" => "TITUS Osco-Umbrian Corpus",
    "titus-sogdian" => "TITUS Sogdian Corpora",
    "titus-tocharian-a" => "TITUS Tocharian A Corpus",
    "turkic-pd" => "PD Turkic reference shelf",
    "typikon-bible" => "The 1688 Bucharest Bible",
    "vuk-danicic" => "The Vuk–Daničić Serbian Bible"
  }.freeze

  # row number → [[name cell, whole row], ...] (a few numbers repeat).
  def rows
    @rows ||= File.foreach(File.join(ROOT, "docs/02-sources.md")).each_with_object({}) do |line, acc|
      next unless (m = line.match(/\A\| (\d+) \| ([^|]*)\|/))

      (acc[m[1].to_i] ||= []) << [m[2], line]
    end
  end

  def needles_for(slug, adapter_file)
    out = [slug, *NEEDLES[slug]]
    out << "#{Regexp.last_match(1)}.wikisource" if slug =~ /\A([a-z]+)-wikisource\z/
    if adapter_file && File.exist?(adapter_file)
      lang = File.read(adapter_file)[%r{kaikki\.org/dictionary/([^/"\s]+)/}, 1]
      out.push("kaikki.org/dictionary/#{lang}", "kaikki.org/dictionary/#{URI.decode_www_form_component(lang)}") if lang
    end
    out
  end

  def adapter_file(config_text)
    klass = config_text[/^\s+adapter:\s*Nabu::Adapters::(\w+)/, 1] or return nil
    snake = klass.gsub(/([a-z\d])([A-Z])/, '\1_\2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').downcase
    File.join(ROOT, "lib/nabu/adapters/#{snake}.rb")
  end

  def test_every_row_pointer_names_the_sources_own_row
    wrong = []
    Dir[File.join(ROOT, "config/sources/*.yml")].each do |path|
      text = File.read(path)
      row = text.lines.first[/02-sources row (\d+)/, 1] or next
      slug = File.basename(path, ".yml")
      found = rows.fetch(row.to_i, [])
      needles = needles_for(slug, adapter_file(text)).map(&:downcase)
      next if found.any? do |cell, line|
        needles.any? { |n| cell.downcase.include?(n) } || line.include?("`#{slug}`")
      end

      wrong << "#{slug}: row #{row} is #{found.dig(0, 0).to_s.strip[0, 70].inspect}"
    end
    assert_empty wrong.sort, "source configurations pointing at another source's row"
  end
end
