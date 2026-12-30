# frozen_string_literal: true

module Nabu
  # The wiktextract family's code list: every Wiktionary lang_code a
  # family shelf reads (each shelf's .wiktextract_codes; test-guarded
  # against the registry). The hub's fetch splits them all in one pass
  # over the dump (Adapters::Wiktextract.ensure_split!); a code missing
  # here still works — the shelf's fetch splits it on demand.
  #
  # Fetch-side on purpose: the list decides only which split files a hub
  # pass writes, and a shelf parses its own split file, which its
  # canonical identity covers. Held outside adapters/, it sits in no
  # shelf's parser closure, so a code added for a new shelf leaves every
  # held shelf's derivation stamp as it was (DerivationFingerprint).
  module WiktextractFamily
    CODES = %w[
      aav-pro ain akk alg-pro alv-yrd-pro ang ar arc arn ath-pro axm ber-pro bnt-ngu-pro bnt-pro
      bnt-sab-pro bo br bsk ca cau-nkh-pro ccs-gzn-pro ccs-pro cel-bry-pro cel-gau cel-pro chg chm-pro ckt
      cmc-pro cmg cms cnx cu cy dra-pro dra-sdo-pro dru-pro dum dv elx enm et ett eu euq-pro fa frm fro ga
      gd gem-pro gez ghc gmh gmq-osw gmq-pro gmw-pro gmy goh got grc grk-pro gv hai hit hmx-pro hu
      iir-nur-pro iir-pro inc-pro ine-ana-pro ine-bsl-pro ine-pro ine-toc-pro inm ira-pro iro-nor-pro
      itc-pro itl izh jpx-pro jpx-ryu-pro kaw kca-pro ket kho kn ko koi kpv krl kw la lud map-ata-pro
      map-pro mdf mga mhr mkh-ban-pro mkh-vie-pro ml mnc mns-cen mns-nor mns-pro mrj mul mxi myv myz
      nai-mus-pro nci new nio niv non obm obr oc oco odt ofs oge ojp okm okz olo omq-mxt-pro omx onw orv
      os osc osn osp osx ota otk oty oui pa peo pgl phi-pro phn pi pox poz-cet-pro poz-mcm-pro poz-mic-pro
      poz-mly-pro poz-msa-pro poz-oce-pro poz-pep-pro poz-pnp-pro poz-pol-pro poz-pro pqe-pro pra pro pyx
      qfa-yen-pro qwc ryu sa sco se sel-pro sem-amm sem-pro sem-srb sga sh si sit-bdi-pro sit-nas-pro
      sit-pro sjd sje sju sla-pro sma smi-pro smj smn sms sog spx sqj-pro sux syc syd-pro ta tai-pro
      tbq-kuk-pro te tpw trk-oat trk-pro tup-gua-pro tuw-pro txb txg tyz udm urj-fin-pro urj-mdv-pro
      urj-prm-pro urj-pro vep vi vot vro wlm xbc xce xcl xcr xfa xgn-pro xht xib xlc xld xlp xls xlu xly
      xmr xng xpg xpi xpm xpr xpu xsa xsc-pro xsc-sak-pro xsc-sar-pro xsc-skw-pro xto xum xve xzh ykg
      yrk-tun yux za zh zko zle-ort zlw-ocs zlw-opl zlw-osk zlw-slv
    ].freeze
  end
end
