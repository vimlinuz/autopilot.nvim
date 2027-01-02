use serde_json::Value;

pub fn fim_prompt(input: &Value) -> String {
    let hint = input["fim_hint"].as_str().unwrap_or_default();
    let prefix = input["prefix"].as_str().unwrap_or_default();
    format!("{hint}{prefix}")
}

pub fn chat_prompt(input: &Value, filetype: &str) -> String {
    let instruction = if filetype == "markdown" {
        "Continue the Markdown document at <cursor>. Match the surrounding language, style and formatting. Return only a short insertion, including any necessary leading space, without repeating context or adding commentary.".to_owned()
    } else {
        format!(
            "Return only the missing code at <cursor>. Filetype: {filetype}. Continue directly from the preceding characters. Preserve necessary whitespace. Do not repeat context or include Markdown fences or explanations."
        )
    };
    let chat = &input["chat"];
    let context = |before: &str, after: &str| {
        if chat["context_order"] == "suffix_first" {
            format!("<contextAfterCursor>\n{after}\n<contextBeforeCursor>\n{before}<cursor>")
        } else {
            format!("{before}<cursor>{after}")
        }
    };
    let mut prompt = format!("{instruction}\n");
    if chat["include_examples"] == true {
        let examples = if filetype == "markdown" {
            [
                ("See the doc", " for details.", "umentation"),
                ("A quick ", " guide", "start"),
            ]
        } else {
            [
                ("print(mes", ")", "sage"),
                ("total = price ", " quantity", "*"),
            ]
        };
        for (before, after, insertion) in examples {
            prompt.push_str(&format!(
                "Example:\n{}\nInsertion: {insertion}\n",
                context(before, after)
            ));
        }
        prompt.push_str("Complete this:\n");
    }
    prompt.push_str(&context(
        input["prefix"].as_str().unwrap_or_default(),
        input["suffix"].as_str().unwrap_or_default(),
    ));
    prompt
}
