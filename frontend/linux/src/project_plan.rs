//! Portable project plan wire format and deterministic workload calculation.
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all="camelCase")]
pub struct WorkItem {
    pub section: String, pub title: String, pub count: u32, pub completed: u32, pub minutes: u32,
    #[serde(default, skip_serializing_if="Option::is_none")] pub completed_minutes: Option<u32>,
}
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all="camelCase")]
pub struct StudyEntry { pub date: String, pub actual: u32, pub earned: u32 }
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all="camelCase")]
pub struct ProjectPlan {
    #[serde(default, skip_serializing_if="Option::is_none")] pub history: Option<Vec<StudyEntry>>,
    pub enabled: bool, pub extra_minutes: u32, pub extra_per_lesson: bool,
    pub speed_percent: u32, pub study_days: u32,
    #[serde(default, skip_serializing_if="Option::is_none")] pub weekday_mask: Option<u32>,
    #[serde(default, skip_serializing_if="Option::is_none")] pub daily_capacity: Option<u32>,
    pub items: Vec<WorkItem>,
}
impl Default for ProjectPlan { fn default()->Self { Self { enabled:false,extra_minutes:30,extra_per_lesson:false,speed_percent:100,study_days:5,weekday_mask:None,daily_capacity:None,history:None,items:vec![] } } }
impl ProjectPlan {
    pub fn mask(&self)->u32{self.weekday_mask.unwrap_or((1<<self.study_days.clamp(1,7))-1)}
    pub fn valid(&self)->bool {
        self.history.as_ref().map_or(true,|r|valid_history(r)) && self.extra_minutes<=1440 && (50..=300).contains(&self.speed_percent) && (1..=7).contains(&self.study_days) && self.weekday_mask.map_or(true,|m|(1..=127).contains(&m)&&m.count_ones()==self.study_days) && self.daily_capacity.map_or(true,|m|m<=1440) && self.items.len()<=500 &&
        self.items.iter().all(|r| !r.title.trim().is_empty() && r.title.len()<=500 && r.section.len()<=500 && !r.title.chars().chain(r.section.chars()).any(|c|matches!(c,'\t'|'\r'|'\n')) && (1..=10000).contains(&r.count) && r.completed<=r.count && r.minutes<=525600 && r.completed_minutes.map_or(true,|m| m<=r.minutes && (r.completed!=0||m==0) && (r.completed!=r.count||m==r.minutes))) &&
        self.items.iter().map(|r|r.count as u64).sum::<u64>()<=100000 && self.items.iter().map(|r|r.minutes as u64).sum::<u64>()<=525600
    }
    pub fn tsv(&self)->String { self.items.iter().map(|r|format!("{}\t{}\t{}\t{}\t{}\t{}",r.section,r.title,r.count,r.completed,r.minutes,r.completed_minutes.map(|m|m.to_string()).unwrap_or_default())).collect::<Vec<_>>().join("\n") }
    pub fn parse(text:&str)->Result<Vec<WorkItem>,String> {
        if text.len()>600000 {return Err("Workload import exceeds size limit.".into());}
        let mut items=vec![];
        for line in text.lines().filter(|l|!l.is_empty()&&*l!="Section\tTitle\tCount\tCompleted\tMinutes\tCompleted minutes") {
            let c:Vec<_>=line.split('\t').collect();if !(5..=6).contains(&c.len()){return Err("Expected five or six tab-separated columns.".into());}
            let n=|x:&str|x.parse::<u32>().map_err(|_|"Invalid workload number.".to_string());
            items.push(WorkItem{section:c[0].into(),title:c[1].into(),count:n(c[2])?,completed:n(c[3])?,minutes:n(c[4])?,completed_minutes:match c.get(5){Some(v) if !v.is_empty()=>Some(n(v)?),_=>None}});
        }
        let plan=Self{items,..Default::default()};if !plan.valid(){return Err("Invalid workload rows or limits.".into());}Ok(plan.items)
    }
    pub fn section_summaries(text:&str)->Result<(Vec<WorkItem>,usize),String>{
        if text.len()>200000{return Err("Course text is too large.".into());}
        let lines:Vec<_>=text.lines().map(str::trim).filter(|s|!s.is_empty()).collect();let mut rows=BTreeMap::new();let mut skipped=0;
        fn parse_details(s:&str)->Option<(u32,u32,u32)>{
            let (counts,duration)=s.split_once('|')?;let (done,count)=counts.split_once('/')?;let done=done.trim().parse::<u32>().ok()?;let count=count.trim().parse::<u32>().ok()?;
            let duration:String=duration.chars().filter(|c|!c.is_whitespace()).collect();let (hours,rest)=if let Some((h,r))=duration.split_once("hr"){(h.parse::<u32>().ok()?,r)}else{(0,duration.as_str())};
            let minutes=if rest.is_empty()&&duration.ends_with("hr"){0}else{rest.strip_suffix("min")?.parse::<u32>().ok()?};if hours>8760||minutes>525600{return None;}Some((done,count,hours*60+minutes))
        }
        for(i,line)in lines.iter().enumerate(){let Some((prefix,tail))=line.split_once(' ')else{continue;};if !prefix.eq_ignore_ascii_case("Section"){continue;}let Some((number,title))=tail.split_once(':')else{continue;};let Ok(number)=number.trim().parse::<u32>()else{continue;};let title=title.trim();if number==0||number>9999||title.is_empty(){continue;}
            let Some((completed,count,minutes))=lines.get(i+1).and_then(|s|parse_details(s))else{skipped+=1;continue;};let row=WorkItem{section:format!("{number:02}. {title}"),title:title.into(),count,completed,minutes,completed_minutes:None};if let Some(old)=rows.insert(number,row.clone()){if old!=row{return Err("Conflicting section summaries. Review the text.".into());}}
        }
        let p=Self{items:rows.into_values().collect(),..Default::default()};if p.items.is_empty()||!p.valid(){return Err("No valid course sections, or invalid counts/durations.".into());}Ok((p.items,skipped))
    }
    pub fn metrics(&self,deadline:&str,today:&str)->Metrics {
        let(mut count,mut completed,mut runtime,mut credited,mut estimated)=(0u32,0u32,0.0f64,0.0f64,false);
        let mut groups=BTreeMap::new();
        for r in &self.items {count+=r.count;completed+=r.completed;runtime+=r.minutes as f64;credited+=if r.completed==0{0.0}else if r.completed==r.count{r.minutes as f64}else{r.completed_minutes.map(|m|m as f64).unwrap_or(r.minutes as f64*r.completed as f64/r.count.max(1) as f64)};estimated|=r.completed>0&&r.completed<r.count&&r.completed_minutes.is_none();let k=if r.section.is_empty(){&r.title}else{&r.section};let v=groups.entry(k).or_insert(false);*v|=r.completed<r.count;}
        let rate=self.speed_percent.max(1) as f64/100.0;
        let total=runtime/rate+self.extra_minutes as f64*(if self.extra_per_lesson{count as usize}else{groups.len()}) as f64;
        let remaining=((runtime-credited)/rate+self.extra_minutes as f64*(if self.extra_per_lesson{(count-completed) as usize}else{groups.values().filter(|v|**v).count()}) as f64).max(0.0);
        let mut days=0;
        if let(Some(a),Some(b))=(day_number(today),day_number(deadline)){if b>=a{let n=(b-a+1) as u32;days=n/7*self.mask().count_ones();for i in 0..n%7{if self.mask() & (1 << (a+i as i64+3).rem_euclid(7)) !=0{days+=1;}}}}
        let capacity=self.daily_capacity.unwrap_or(0);let needed=if capacity>0{Some((remaining/capacity as f64).ceil() as i64)}else{None};
        let mut forecast=None;
        if let (Some(a),Some(n))=(day_number(today),needed){let per=self.mask().count_ones() as i64;if n>0&&n<=36500&&per>0{let base=a+(n-1)/per*7;let mut left=(n-1)%per+1;for i in 0..7{if self.mask()&(1<<(base+i+3).rem_euclid(7))!=0{left-=1;if left==0{forecast=Some(date_from_day(base+i));break;}}}}}
        let shortfall=if capacity>0&&!deadline.is_empty(){Some((remaining-capacity as f64*days as f64).max(0.0))}else{None};
        Metrics{count,completed,total,remaining,days,estimated,forecast,shortfall,fraction:if total>0.0{(1.0-remaining/total).clamp(0.0,1.0)}else if count>0{completed as f64/count as f64}else{0.0}}
    }
}
// Gregorian day number, relative to 1970-01-01. Date-only arithmetic is DST-independent.
pub fn day_number(s:&str)->Option<i64>{
    if s.len()!=10||s.as_bytes()[4]!=b'-'||s.as_bytes()[7]!=b'-'||!s.bytes().enumerate().all(|(i,c)|i==4||i==7||c.is_ascii_digit()){return None;}
    let y:i64=s.get(0..4)?.parse().ok()?;let m:i64=s.get(5..7)?.parse().ok()?;let d:i64=s.get(8..10)?.parse().ok()?;
    let leap=y%4==0&&(y%100!=0||y%400==0);let lens=[31,if leap{29}else{28},31,30,31,30,31,31,30,31,30,31];if y<1||!(1..=12).contains(&m)||d<1||d>lens[(m-1) as usize]{return None;}
    let y=y-if m<=2{1}else{0};let era=y.div_euclid(400);let yoe=y-era*400;let mp=m+if m>2{-3}else{9};let doy=(153*mp+2)/5+d-1;Some(era*146097+yoe*365+yoe/4-yoe/100+doy-719468)
}
pub fn date_from_day(day:i64)->String {
    let z=day+719468;let era=z.div_euclid(146097);let doe=z-era*146097;let yoe=(doe-doe/1460+doe/36524-doe/146096)/365;let y=yoe+era*400;let doy=doe-(365*yoe+yoe/4-yoe/100);let mp=(5*doy+2)/153;let d=doy-(153*mp+2)/5+1;let m=mp+if mp<10{3}else{-9};let y=y+if m<=2{1}else{0};format!("{y:04}-{m:02}-{d:02}")
}
pub struct Metrics {pub forecast:Option<String>,pub shortfall:Option<f64>,pub count:u32,pub completed:u32,pub total:f64,pub remaining:f64,pub days:u32,pub estimated:bool,pub fraction:f64}
impl Metrics {
    pub fn summary(&self,deadline:&str)->String {let mut result=format!("{}/{} items · {} left{}",self.completed,self.count,duration(self.remaining),if self.estimated{" (estimated)"}else{""});if self.count>0&&self.remaining>0.0&&!deadline.is_empty(){if self.days>0{result+=&format!(" · {} min / study day · {} days left",(self.remaining/self.days as f64).ceil() as u32,self.days);}else{result+=" · No study days remain";}}if let Some(f)=&self.forecast{result+=&format!(" · Estimated finish {f}");}if self.remaining>0.0{if let Some(s)=self.shortfall{if s>0.0{result+=&format!(" · Capacity shortfall {}",duration(s));}else{result+=" · Within planned capacity";}}}result}
}
pub fn duration(m:f64)->String {let n=m.max(0.0).ceil() as u64;format!("{}h {}m",n/60,n%60)}
#[cfg(test)] mod tests {
    use super::*;
    #[test] fn screenshot_section_text(){let (r,skipped)=ProjectPlan::section_summaries("Section 8: Subnetting\n0 / 16 | 1hr 37min\nSection 1: Welcome\n7 / 7 | 29min\nSection 9: Cropped").unwrap();assert_eq!(r.len(),2);assert_eq!(r[0].minutes,29);assert_eq!(r[1].minutes,97);assert_eq!(skipped,1);assert!(ProjectPlan::section_summaries("Section 2: Bad\n2 / 1 | 2min").is_err());}
    #[test] fn custom_weekdays_and_capacity(){let p=ProjectPlan{enabled:true,extra_minutes:0,study_days:3,weekday_mask:Some(37),daily_capacity:Some(60),history:None,items:ProjectPlan::parse("A\tCourse\t1\t0\t140").unwrap()};assert!(p.valid());let m=p.metrics("2026-12-07","2026-12-03");assert_eq!(m.days,2);assert_eq!(m.shortfall,Some(20.0));assert_eq!(m.forecast.as_deref(),Some("2026-12-09"));assert_eq!(date_from_day(day_number("2028-02-29").unwrap()),"2028-02-29");}
    #[test] fn project_metrics_and_import(){let items=ProjectPlan::parse("A\tLesson 1\t1\t1\t20\t\nA\tLesson 2\t1\t0\t40\t\nB\tModule\t2\t1\t60\t20").unwrap();let p=ProjectPlan{enabled:true,items,..Default::default()};let m=p.metrics("2026-12-07","2026-12-03");assert_eq!((m.count,m.completed,m.days),(4,2,3));assert_eq!(m.remaining,140.0);assert_eq!(m.total,180.0);assert!(!m.estimated);assert_eq!(ProjectPlan::parse(&p.tsv()).unwrap(),p.items);assert!(ProjectPlan::parse("A\tbad\t2\t3\t60").is_err());}
}

pub fn valid_history(rows:&[StudyEntry])->bool {
    let mut dates=std::collections::BTreeSet::new();rows.len()<=2000&&rows.iter().all(|r|day_number(&r.date).is_some()&&dates.insert(&r.date)&&(1..=1440).contains(&r.actual)&&r.earned<=525600)
}
pub fn parse_history(text:&str)->Result<Vec<StudyEntry>,String>{
    if text.len()>100000{return Err("Study history is too large.".into());}
    let mut rows=vec![];for line in text.lines().filter(|l|!l.is_empty()) {let c:Vec<_>=line.split('\t').collect();if c.len()!=3{return Err("Expected date, actual minutes, credited minutes.".into());}let actual=c[1].parse::<u32>().map_err(|_|"Invalid actual minutes")?;let earned=c[2].parse::<u32>().map_err(|_|"Invalid credited minutes")?;rows.push(StudyEntry{date:c[0].into(),actual,earned});}
    if !valid_history(&rows){return Err("Invalid study history or duplicate dates.".into());}rows.sort_by(|a,b|a.date.cmp(&b.date));Ok(rows)
}
pub fn history_tsv(rows:&[StudyEntry])->String{let mut r=rows.to_vec();r.sort_by(|a,b|a.date.cmp(&b.date));r.iter().map(|e|format!("{}\t{}\t{}",e.date,e.actual,e.earned)).collect::<Vec<_>>().join("\n")}
impl ProjectPlan {
    pub fn history_summary(&self,due:&str,today:&str)->String {
        let Some(day)=day_number(today)else{return String::new();};let rows=self.history.as_deref().unwrap_or(&[]).iter().filter_map(|r|{let d=day_number(&r.date)?;if d>=day-13&&d<=day{Some((d,r))}else{None}}).collect::<Vec<_>>();
        let actual:u64=rows.iter().map(|(_,r)|r.actual as u64).sum();let earned:u64=rows.iter().map(|(_,r)|r.earned as u64).sum();let elapsed=rows.iter().map(|(d,_)|*d).min().map(|d|day-d+1).unwrap_or(0);
        let left=self.metrics(due,today).remaining;let days=if earned>0{(left*elapsed as f64/earned as f64).ceil() as i64}else{0};
        format!("Last 14 days: {} actual · {} workload credited{}",duration(actual as f64),duration(earned as f64),if days>0&&days<=36500{format!(" · Historical finish {}",date_from_day(day+days))}else{String::new()})
    }
}
// All timestamps are Unix seconds; callers construct local civil day windows using GLib.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub struct StudySlot {pub start:i64,pub end:i64}
impl StudySlot {pub fn minutes(&self)->i64{(self.end-self.start)/60}}
#[derive(Clone,Copy,Debug)]
pub struct StudyWindow {pub day_start:i64,pub day_end:i64,pub start:i64,pub end:i64}
pub fn allocate_study(windows:&[StudyWindow],busy:&[StudySlot],reserved:&[StudySlot],now:i64,remaining:i64,capacity:i64)->Vec<StudySlot>{
    let mut left=(remaining-reserved.iter().map(|r|(r.end-r.start.max(now)).max(0)/60).sum::<i64>()).max(0);let mut result=vec![];let mut busy=busy.to_vec();busy.sort_by_key(|b|b.start);
    for day in windows {if left<=0{break;}let mut cursor=day.start.max(((now+59)/60)*60);let used=reserved.iter().map(|r|(r.end.min(day.day_end)-r.start.max(day.day_start).max(now)).max(0)/60).sum::<i64>();let mut budget=left.min((capacity-used).max(0));let sentinel=StudySlot{start:day.end,end:day.end};
        for b in busy.iter().filter(|r|r.start<day.end&&r.end>day.start).chain(std::iter::once(&sentinel)){if cursor>=day.end||budget<=0{break;}let n=budget.min((b.start.min(day.end)-cursor).max(0)/60);if n>0{result.push(StudySlot{start:cursor,end:cursor+n*60});budget-=n;left-=n;}cursor=cursor.max(b.end);}
    }result
}
#[cfg(test)] mod study_tests {
    use super::*;
    #[test] fn logs_and_allocation(){let entries=parse_history("2026-12-02\t60\t90\n2026-12-03\t30\t45").unwrap();assert_eq!(entries.len(),2);assert!(parse_history("2026-12-02\t1\t0\n2026-12-02\t1\t0").is_err());let w=StudyWindow{day_start:0,day_end:86400,start:9*3600,end:12*3600};let b=StudySlot{start:9*3600+30*60,end:10*3600};let result=allocate_study(&[w],&[b],&[],0,90,90);assert_eq!(result,vec![StudySlot{start:9*3600,end:9*3600+30*60},StudySlot{start:10*3600,end:11*3600}]);}
}

pub struct CourseMerge {pub items:Vec<WorkItem>,pub added:usize,pub updated:usize,pub retained:usize,pub conflicts:usize}
pub fn merge_course_sections(existing:&[WorkItem],incoming:&[WorkItem])->Result<CourseMerge,String>{
    fn key(r:&WorkItem)->String {let name=if r.section.is_empty(){&r.title}else{&r.section};if let Some((number,_))=name.split_once('.') {if let Ok(n)=number.parse::<u32>(){if n>0{return format!("section:{n}");}}}name.trim().to_lowercase()}
    let mut result=CourseMerge{items:existing.to_vec(),added:0,updated:0,retained:0,conflicts:0};
    for r in incoming {let k=key(r);let indices=result.items.iter().enumerate().filter_map(|(i,x)|if key(x)==k{Some(i)}else{None}).collect::<Vec<_>>();if indices.is_empty(){result.items.push(r.clone());result.added+=1;continue;}
        let count:u32=indices.iter().map(|i|result.items[*i].count).sum();let minutes:u32=indices.iter().map(|i|result.items[*i].minutes).sum();if count!=r.count||minutes!=r.minutes{result.conflicts+=1;continue;}let old=&mut result.items[indices[0]];if indices.len()==1&&old.count>1&&r.completed>old.completed{old.completed=r.completed;old.completed_minutes=None;result.updated+=1;}else{result.retained+=1;}}
    if ! (ProjectPlan{items:result.items.clone(),..Default::default()}).valid(){return Err("Merged workload exceeds limits.".into());}Ok(result)
}
