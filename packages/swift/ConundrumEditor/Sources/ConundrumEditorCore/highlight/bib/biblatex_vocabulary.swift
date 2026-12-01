//
//  biblatex_vocabulary.swift
//  ConundrumEditor
//

/// Entry types and field names recognised by the BibLaTeX highlighter (biblatex data model plus the
/// classic BibTeX names and common tool extras). Anything else is still highlighted, just as "unknown".
enum BibLaTeXVocabulary {
  static let entryTypes: Set<String> = [
    // biblatex
    "article", "book", "mvbook", "inbook", "bookinbook", "suppbook", "booklet", "collection",
    "mvcollection", "incollection", "suppcollection", "dataset", "manual", "misc", "online", "patent",
    "periodical", "suppperiodical", "proceedings", "mvproceedings", "inproceedings", "reference",
    "mvreference", "inreference", "report", "set", "software", "thesis", "unpublished", "xdata",
    "customa", "customb", "customc", "customd", "custome", "customf",
    // aliases and BibTeX legacy
    "conference", "electronic", "mastersthesis", "phdthesis", "techreport", "www",
    // biblatex "unsupported" types that styles commonly handle
    "artwork", "audio", "bibnote", "commentary", "image", "jurisdiction", "legislation", "legal",
    "letter", "movie", "music", "performance", "review", "standard", "video",
    // special
    "string", "preamble", "comment",
  ]

  static let fieldNames: Set<String> = [
    "abstract", "addendum", "afterword", "annotation", "annotator", "author", "authortype",
    "bookauthor", "bookpagination", "booksubtitle", "booktitle", "booktitleaddon", "chapter",
    "commentator", "date", "doi", "edition", "editor", "editora", "editorb", "editorc", "editortype",
    "editoratype", "editorbtype", "editorctype", "eid", "entrysubtype", "eprint", "eprintclass",
    "eprinttype", "eventdate", "eventtitle", "eventtitleaddon", "file", "foreword", "holder",
    "howpublished", "indextitle", "institution", "introduction", "isan", "isbn", "ismn", "isrn",
    "issn", "issue", "issuesubtitle", "issuetitle", "issuetitleaddon", "iswc", "journalsubtitle",
    "journaltitle", "journaltitleaddon", "label", "language", "library", "location", "mainsubtitle",
    "maintitle", "maintitleaddon", "month", "nameaddon", "note", "number", "organization", "origdate",
    "origlanguage", "origlocation", "origpublisher", "origtitle", "pages", "pagetotal", "pagination",
    "part", "publisher", "pubstate", "reprinttitle", "series", "shortauthor", "shorteditor",
    "shorthand", "shorthandintro", "shortjournal", "shortseries", "shorttitle", "subtitle", "title",
    "titleaddon", "translator", "type", "url", "urldate", "venue", "version", "volume", "volumes",
    "year",
    // special fields
    "crossref", "entryset", "execute", "gender", "langid", "langidopts", "ids", "indexsorttitle",
    "keywords", "options", "presort", "related", "relatedoptions", "relatedtype", "relatedstring",
    "sortkey", "sortname", "sortshorthand", "sorttitle", "sortyear", "xdata", "xref",
    // custom fields
    "namea", "nameb", "namec", "nameatype", "namebtype", "namectype",
    "lista", "listb", "listc", "listd", "liste", "listf",
    "usera", "userb", "userc", "userd", "usere", "userf", "verba", "verbb", "verbc",
    // BibTeX legacy aliases
    "address", "annote", "archiveprefix", "journal", "key", "primaryclass", "school",
    // date parts some tools emit
    "day", "endyear", "endmonth", "endday",
  ]
}
