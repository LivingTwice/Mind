import Foundation

/// Source offsets are UTF-16, the same coordinate system as NSTextView and NSRange.
struct Outline {
    enum Style:Equatable {
        case paragraph, bullet, number, task, quote, heading
        func marker(_ n:Int=1)->String {
            switch self {
            case .paragraph: return ""
            case .bullet: return "- "
            case .number: return "\(n). "
            case .task: return "- [ ] "
            case .heading: return "## "
            case .quote: return "> "
            }
        }
        var isList:Bool { [.bullet,.number,.task].contains(self) }
    }
    struct Row {
        private static let regex=try! NSRegularExpression(pattern:#"^([ \t]*)((?:[-+*•] +)?\[[ xX]\] +|[-+*•] +|[0-9]{1,8}[.)] +|> +|#{1,6} +)?"#)
        let indent:String, marker:String, text:String, style:Style
        var completed:Bool {style == .task && marker.lowercased().contains("[x]")}
        var depth:Int {indent.replacingOccurrences(of:"\t",with:"  ").count/2}
        var length:Int {indent.utf16.count + marker.utf16.count}
        var number:Int {Int(marker.prefix(while:\.isNumber)) ?? 1}
        init(_ line:String) {
            let ns=line as NSString
            let m=Self.regex.firstMatch(in:line,range:NSRange(location:0,length:ns.length))!
            indent=ns.substring(with:m.range(at:1))
            marker=m.range(at:2).location == NSNotFound ? "":ns.substring(with:m.range(at:2))
            text=ns.substring(from:m.range.length)
            if marker.isEmpty {style = .paragraph}
            else if marker.contains("[") {style = .task}
            else if marker.first?.isNumber==true {style = .number}
            else if marker.first=="#" {style = .heading}
            else if marker.first==">" {style = .quote}
            else {style = .bullet}
        }
        var toggled:String {
            guard style == .task else {return indent+marker+text}
            let new=completed ? marker.lowercased().replacingOccurrences(of:"[x]",with:"[ ]"):marker.replacingOccurrences(of:"[ ]",with:"[x]")
            return indent+new+text
        }
        var dedented:String {
            String(indent.dropLast(indent.hasSuffix("  ") ? 2:1))
        }
    }
    struct Edit {
        let range:NSRange, replacement:String, selection:NSRange
        init(_ range:NSRange,_ replacement:String,_ cursor:Int,_ length:Int=0){
            self.range=range;self.replacement=replacement;self.selection=NSRange(location:cursor,length:length)
        }
        func applying(to text:String)->String {(text as NSString).replacingCharacters(in:range,with:replacement)}
    }
    enum Action {case enter,indent,outdent,backspace,toggle,moveUp,moveDown,format(Style),head(Int),wrap(String,String)}
    static func edit(_ text:String,_ selection:NSRange,_ action:Action)->Edit? {
        let ns=text as NSString
        guard selection.location != NSNotFound,NSMaxRange(selection)<=ns.length else {return nil}
        var lines=ns.lineRange(for:selection)
        while lines.length>0 && [10,13].contains(ns.character(at:NSMaxRange(lines)-1)) {lines.length-=1}
        let parts=ns.substring(with:lines).components(separatedBy:"\n").map(Row.init)
        guard let row=parts.first else {return nil}
        let offset=selection.location-lines.location
        func prefix(_ value:String)->Edit {
            Edit(NSRange(location:lines.location,length:row.length),value,lines.location+value.utf16.count)
        }
        switch action {
        case .moveUp,.moveDown:
            let selected=min(selection.length,max(0,lines.length-offset))
            // Keep each numbered position, moving only its text and tracking the caret
            // through a possible change in marker width (for instance 9 → 10).
            func moved(_ range:NSRange,_ other:String,up:Bool)->Edit {
                let neighbour=Row(other)
                let ordered=up ? parts+[neighbour]:[neighbour]+parts
                let originals=up ? [neighbour]+parts:parts+[neighbour]
                let numbered=ordered.allSatisfy{$0.style == .number && $0.depth == row.depth}
                var result=[String]()
                var start=0,stop=0,source=0,destination=0
                for (i,p) in ordered.enumerated() {
                    let slot=numbered ? originals[i]:p
                    let line=slot.indent+slot.marker+p.text
                    if up ? i<parts.count:i>0 {
                        let length=p.length+p.text.utf16.count
                        func updated(_ point:Int,_ value:inout Int) {
                            if point>=source && point<=source+length {
                                let local=point-source
                                value=destination+(local<p.length ? min(local,slot.length):slot.length+local-p.length)
                            }
                        }
                        updated(min(offset,lines.length),&start)
                        updated(min(offset+selected,lines.length),&stop)
                        source+=length+1
                    }
                    result.append(line)
                    destination+=line.utf16.count+1
                }
                return Edit(range,result.joined(separator:"\n"),range.location+start,max(0,stop-start))
            }
            if case .moveUp=action {
                guard lines.location>0 else {return nil}
                let prev=ns.lineRange(for:NSRange(location:lines.location-1,length:0))
                let previous=ns.substring(with:prev).trimmingCharacters(in:.newlines)
                let range=NSRange(location:prev.location,length:NSMaxRange(lines)-prev.location)
                return moved(range,previous,up:true)
            }
            guard NSMaxRange(lines)+1<ns.length else {return nil}
            let next=ns.lineRange(for:NSRange(location:NSMaxRange(lines)+1,length:0))
            let following=ns.substring(with:next).trimmingCharacters(in:.newlines)
            let range=NSRange(location:lines.location,length:next.location+following.utf16.count-lines.location)
            return moved(range,following,up:false)
        case .wrap(let l,let r):
            var span=selection
            let a=l.utf16.count,b=r.utf16.count
            let selected=ns.substring(with:selection)
            if selected.hasPrefix(l),selected.hasSuffix(r),selection.length>=a+b {
                return Edit(span,String(selected.dropFirst(l.count).dropLast(r.count)),span.location,span.length-a-b)
            }
            if selection.location>=a,NSMaxRange(selection)+b<=ns.length,
               ns.substring(with:NSRange(location:selection.location-a,length:a))==l,
               ns.substring(with:NSRange(location:NSMaxRange(selection),length:b))==r {
                span.location-=a;span.length+=a+b
                return Edit(span,selected,span.location,selection.length)
            }
            return Edit(span,l+selected+r,span.location+a,selection.length)
        case .backspace:
            guard row.style != .paragraph,selection.length==0,offset==row.length else {return nil}
            return prefix(row.indent.isEmpty ? "":row.dedented+row.marker)
        case .enter:
            guard row.style.isList || row.style == .quote,offset>=row.length,parts.count==1,NSMaxRange(selection)<=NSMaxRange(lines) else {return nil}
            if row.text.clean.isEmpty {
                let value=row.indent.isEmpty ? "":row.dedented+row.marker
                return Edit(lines,value,lines.location+value.utf16.count)
            }
            let marker=row.style == .number ? "\(row.number+1). ":(row.style == .task ? "- [ ] ":row.marker)
            let next="\n"+row.indent+marker
            if row.style == .number {
                // Inserting in the middle keeps the rest of the same numbered level consecutive.
                var end=NSMaxRange(lines),number=row.number+2
                var tail=""
                while end<ns.length && ns.character(at:end)==10 && end+1<ns.length {
                    let range=ns.lineRange(for:NSRange(location:end+1,length:0))
                    let raw=ns.substring(with:range).trimmingCharacters(in:.newlines)
                    let following=Row(raw)
                    if following.depth>row.depth {tail+="\n"+raw}
                    else if following.style == .number && following.depth==row.depth {
                        tail+="\n"+following.indent+"\(number). "+following.text;number+=1
                    } else {break}
                    end=range.location+raw.utf16.count
                }
                let suffix=ns.substring(with:NSRange(location:NSMaxRange(selection),length:NSMaxRange(lines)-NSMaxRange(selection)))
                return Edit(NSRange(location:selection.location,length:end-selection.location),next+suffix+tail,selection.location+next.utf16.count)
            }
            return Edit(selection,next,selection.location+next.utf16.count)
        case .toggle:
            guard row.style == .task else {return nil}
            return Edit(NSRange(location:lines.location,length:row.length),String(row.toggled.prefix(row.length)),selection.location,selection.length)
        case .indent,.outdent,.format,.head:
            var counter=[Int:Int]()
            var result=[String]()
            let strip:Bool
            if case .format(let style)=action {strip=parts.allSatisfy{$0.style==style}} else if case .head(let n)=action {strip=n==0 || parts.allSatisfy{$0.marker.clean==String(repeating:"#",count:n)}} else {
                guard parts.count>1 || row.style.isList || !row.indent.isEmpty else {return nil}
                strip=false
            }
            for p in parts {
                var indentation=p.indent,mark=p.marker
                switch action {
                case .indent: if p.depth<12 {indentation+="  "}
                case .outdent: indentation=p.dedented
                case .head(let n): if !p.text.clean.isEmpty || parts.count==1 {indentation="";mark=strip ? "":String(repeating:"#",count:n)+" "}
                case .format(let style):
                    counter=counter.filter{$0.key<=p.depth}
                    counter[p.depth,default:0]+=1
                    mark=strip ? "":(style == .task && p.style == .task ? p.marker:style.marker(counter[p.depth]!))
                default:break
                }
                result.append(indentation+mark+p.text)
            }
            let joined=result.joined(separator:"\n")
            if selection.length>0 {return Edit(lines,joined,lines.location,joined.utf16.count)}
            let first=Row(result[0])
            return Edit(lines,joined,lines.location+first.length+max(0,offset-row.length))
        }
    }
}
