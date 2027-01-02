#import "page.h"

static bool number_of(NSXMLElement *element, NSString *name, double *out) {
    NSScanner *scanner = [NSScanner scannerWithString:[element attributeForName:name].stringValue ?: @""];
    if (![scanner scanDouble:out]) return false;
    [scanner scanString:@"px" intoString:NULL];
    return scanner.atEnd;
}

NSData *limit_masks(NSData *data) {
    if ([data rangeOfData:[NSData dataWithBytes:"<mask" length:5] options:0 range:NSMakeRange(0, data.length)].location == NSNotFound) return data;
    NSXMLDocument *drawing = [[NSXMLDocument alloc] initWithData:data options:NSXMLNodeLoadExternalEntitiesNever | NSXMLNodePreserveWhitespace error:NULL];
    NSScanner *box = [NSScanner scannerWithString:[drawing.rootElement attributeForName:@"viewBox"].stringValue ?: @""];
    box.charactersToBeSkipped = [NSCharacterSet characterSetWithCharactersInString:@" ,\n\r\t"];
    double x, y, w, h;
    if (![box scanDouble:&x] || ![box scanDouble:&y] || ![box scanDouble:&w] || ![box scanDouble:&h] || w <= 0 || h <= 0) return data;
    NSRect near = NSMakeRect(x - w, y - h, 3 * w, 3 * h);
    bool changed = false;
    for (NSXMLElement *mask in [drawing nodesForXPath:@"//*[local-name()='mask'][@maskUnits='userSpaceOnUse']" error:NULL]) {
        NSRect all;
        if (!number_of(mask, @"x", &all.origin.x) || !number_of(mask, @"y", &all.origin.y) || !number_of(mask, @"width", &all.size.width) ||
            !number_of(mask, @"height", &all.size.height) || all.size.width * all.size.height <= 16 * w * h) continue;
        NSRect part = NSIntersectionRect(all, near);
        if (NSIsEmptyRect(part)) continue;
        NSDictionary<NSString *, NSNumber *> *values = @{@"x": @(part.origin.x), @"y": @(part.origin.y), @"width": @(part.size.width), @"height": @(part.size.height)};
        for (NSString *name in values) [mask attributeForName:name].stringValue = values[name].stringValue;
        changed = true;
    }
    return changed ? drawing.XMLData : data;
}
