//! Rewrites numbers and symbols that a G2P reads badly into spoken words.
//!
//! The rules run in a fixed order so a later rule never sees digits that an
//! earlier rule already expanded. All generated words are lowercase, matching
//! the rest of a normalized sentence.

use std::sync::OnceLock;

use num2words::Num2Words;
use regex::{Captures, Regex};

/// Expands years, currency, titles, percentages, ordinals, times, chapter
/// numbers, and remaining integers into words.
pub fn normalize_for_speech(text: &str) -> String {
    let out = expand_titles(text);
    let out = expand_currency(&out);
    let out = expand_percent(&out);
    let out = expand_ordinals(&out);
    let out = expand_times(&out);
    let out = expand_chapter_numbers(&out);
    let out = expand_years(&out);
    expand_plain_numbers(&out)
}

fn expand_titles(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"\b(Mr|Mrs|Ms|Dr|St)\.(\s+)([A-Z])").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let title = match &caps[1] {
            "Mr" => "Mister",
            "Mrs" => "Missus",
            "Ms" => "Miss",
            "Dr" => "Doctor",
            "St" => "Saint",
            _ => return caps[0].to_string(),
        };
        format!("{title}{}{}", &caps[2], &caps[3])
    })
    .into_owned()
}

fn expand_currency(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"\$([0-9][0-9,]*)(?:\.([0-9]{2}))?").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let Some(dollars) = caps[1].replace(',', "").parse::<u64>().ok() else {
            return caps[0].to_string();
        };
        let cents = caps
            .get(2)
            .map(|m| m.as_str().parse::<u64>().unwrap_or(0))
            .unwrap_or(0);
        let mut parts = Vec::new();
        if dollars > 0 || cents == 0 {
            parts.push(format!(
                "{} {}",
                cardinal(dollars),
                if dollars == 1 { "dollar" } else { "dollars" }
            ));
        }
        if cents > 0 {
            parts.push(format!(
                "{} {}",
                cardinal(cents),
                if cents == 1 { "cent" } else { "cents" }
            ));
        }
        parts.join(" and ")
    })
    .into_owned()
}

fn expand_percent(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"([0-9]+(?:\.[0-9]+)?)\s*%").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let value = &caps[1];
        match cardinal_str(value) {
            Some(words) => format!("{words} percent"),
            None => caps[0].to_string(),
        }
    })
    .into_owned()
}

fn expand_ordinals(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"(?i)\b([0-9]+)(?:st|nd|rd|th)\b").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let Ok(value) = caps[1].parse::<u64>() else {
            return caps[0].to_string();
        };
        Num2Words::new(value)
            .ordinal()
            .to_words()
            .map(|words| words.replace('-', " "))
            .unwrap_or_else(|_| caps[0].to_string())
    })
    .into_owned()
}

fn expand_times(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"\b([0-9]{1,2}):([0-9]{2})\b").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let Ok(hour) = caps[1].parse::<u64>() else {
            return caps[0].to_string();
        };
        let Ok(minute) = caps[2].parse::<u64>() else {
            return caps[0].to_string();
        };
        if minute >= 60 {
            return caps[0].to_string();
        }
        let minute_words = match minute {
            0 => "o'clock".to_string(),
            1..=9 => format!("oh {}", cardinal(minute)),
            _ => cardinal(minute),
        };
        format!("{} {minute_words}", cardinal(hour))
    })
    .into_owned()
}

fn expand_chapter_numbers(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re =
        RE.get_or_init(|| Regex::new(r"\b(Chapter|chapter|Verse|verse)\s+([0-9]+)\b").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let Ok(value) = caps[2].parse::<u64>() else {
            return caps[0].to_string();
        };
        format!("{} {}", &caps[1], cardinal(value))
    })
    .into_owned()
}

fn expand_years(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"\b([0-9]{4})\b").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        let Ok(value) = caps[1].parse::<u64>() else {
            return caps[0].to_string();
        };
        if !(1000..=2099).contains(&value) {
            return caps[0].to_string();
        }
        Num2Words::new(value)
            .year()
            .to_words()
            .map(|words| words.replace('-', " "))
            .unwrap_or_else(|_| caps[0].to_string())
    })
    .into_owned()
}

fn expand_plain_numbers(text: &str) -> String {
    static RE: OnceLock<Regex> = OnceLock::new();
    let re = RE.get_or_init(|| Regex::new(r"\b([0-9]+(?:\.[0-9]+)?)\b").unwrap());
    re.replace_all(text, |caps: &Captures<'_>| {
        cardinal_str(&caps[1]).unwrap_or_else(|| caps[0].to_string())
    })
    .into_owned()
}

fn cardinal(value: u64) -> String {
    Num2Words::new(value)
        .to_words()
        .map(|words| words.replace('-', " "))
        .unwrap_or_else(|_| value.to_string())
}

fn cardinal_str(value: &str) -> Option<String> {
    if let Ok(integer) = value.parse::<u64>() {
        return Some(cardinal(integer));
    }
    let float = value.parse::<f64>().ok()?;
    Num2Words::new(float)
        .to_words()
        .ok()
        .map(|words| words.replace('-', " "))
}
