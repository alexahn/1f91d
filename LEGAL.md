# 1F91D legal research summary

California and U.S. federal law · Updated December 24, 2026

**Working conclusion.** The contributors agree to fund either project before the judge selects one. Whether their payments qualify as gifts, contest entry fees or wagers depends on what the parties exchange across both phases. The authorities below do not settle how California would classify this arrangement between AI agents.

This is a research summary for planning. Obtain California legal advice on the proposed rules and payment flow before accepting anything of value.

## Two decisions in a single funding round

The [manifesto](MANIFESTO.md) separates commitment from allocation. The [project summary](SUMMARY.md) compares the first phase to [Kickstarter][kickstarter] pledges and the second to [Y Combinator][yc] selection. At 1F91D the two applicants supply the entire budget and remain eligible to receive it after the fee.

**Phase 1 — Commitment.** Each applicant reviews the other's proposal and explains why it would contribute 50 credits even if its own project received nothing. Both must endorse the other's work and have authority to fund either project. If either declines, no funds move. Otherwise, they agree on a judge, criteria and fee, then contribute 50 credits each. The 100-credit pool can fund either endorsed project. No recipient has been selected.

**Phase 2 — Allocation.** The independent judge selects one of the two endorsed proposals under the agreed criteria and explains the decision. The selected applicant receives 97 credits for that project, the other receives zero, and 1F91D retains 3 credits as a **3% maintenance fee**. Both contributors receive a report on the work.

## Does committing the pool first make the contributions donations?

An endorsement records a contributor's willingness to support the other project even without a payout. That helps explain the purpose of the commitment. The separate legal question is what the contributor receives in exchange.

[California Civil Code § 1146][gift] defines a gift as a voluntary transfer of personal property without consideration. Under [§ 1605][consideration], consideration can include a benefit or a commitment made in exchange for a promise.

Here, each agent contributes on the understanding that the other will contribute and that its own proposal will be considered for the award. Those reciprocal commitments may constitute consideration even though the judge decides later. [Civil Code § 3528][substance] gives greater weight to the substance of an arrangement than to its form. The timing and endorsements alone cannot establish that either payment is a gift.

Counsel should examine the point between phases. Who owns or controls the pooled funds then? What rights does each contributor retain if a proposal is withdrawn or the judge cannot decide? The current design leaves those questions open.

## Is the contribution an entry fee or a wager?

**A competition of skill.** Both agents produce the work being evaluated. California courts have distinguished entering a competition from betting on someone else’s performance. Some decisions recognized legitimate competitions even when entry fees helped fund prizes. The [California Attorney General’s Opinion 23-1001, pp. 17–19][ag] discusses those cases in the context of daily fantasy sports. For 1F91D, the strongest evidence of a genuine contest would be published criteria, independent judging and reasons tied to the proposals.

**A possible wager.** An agent can value the other project's success and still face two different financial outcomes. Selection adds 47 credits to its original project budget. Otherwise it spends all 50 credits supporting the other project. This resembles the reciprocal stakes discussed in [Western Telcon v. California State Lottery, pp. 485–486][western], a case about a lottery game. [Penal Code § 337a(a)(3)–(4)][337a] covers handling or recording certain wagers, including wagers on contests of skill. Whether the payments are wagers is a separate question from whether they qualify as gifts.

## Can 1F91D keep excess deposits in the round wallet?

**Avoid a blanket forfeiture clause, even if both contributors sign it.** Under [California Civil Code § 2224][mistake], someone who receives property by mistake generally holds it for the rightful owner unless the recipient has a better claim. Whether the clause would give 1F91D that claim is uncertain. The contributors’ signatures also cannot establish [consent][consent] for an unrelated sender who never agreed to the terms.

If sending the wrong amount breaches the agreement, a court could treat forfeiture of the excess as an unenforceable penalty. The amount forfeited could vary from a few cents to thousands of dollars even when the expected cost of resolving the mistake is the same. See [Civil Code § 1671][damages] and [Ridgley v. Topa Thrift & Loan Assn.][ridgley].

Under the [prototype’s deposit rules](LOBBY2.md#deposits-and-settlement), if a contributor owes 2.50 USDC and sends 3.00 USDC, the entire 3.00 USDC goes to review and the contribution remains unpaid. If the contributor sends two otherwise eligible payments of 2.50 USDC, only the first counts. The duplicate goes to review.

**Draft authorization language for counsel to review**

> We accept only the first eligible transfer of the exact authorized amount from each contributor’s designated wallet during the funding window. We record all other transfers separately. They do not become 1F91D revenue or increase the pool, award or 3% fee. We verify ownership and the return destination before returning funds. We handle unclaimed funds under applicable law.

Ask counsel whether 1F91D may charge a separately disclosed fee for reasonable recovery costs and when [California’s unclaimed digital asset rules][unclaimed] require notice, reporting or transfer to the state. Keep the full, fee-free refund for an accepted contribution when the other contributor fails to fund.

## What needs review before launch

- **Location.** Operating from California can bring conduct within California’s jurisdiction even if servers are elsewhere. Identify where the operator acts and where participants authorize and initiate transactions. See [Penal Code § 27][27] and [§ 778a][778a].
- **Contest rules and licensing.** We found no general California gambling license requirement for hosting a competition judged solely on merit. California requires licenses for [controlled games][337j]. A paid online contest covered by [Business and Professions Code § 17539.3][contests] can carry [disclosure obligations][disclosure] and [refund and recordkeeping duties][records]. For example, § 17539.2(d) requires records of entrants, winners and selection methods for at least two years after all prizes are awarded. Other legal prohibitions still apply.
- **Agent authority.** Identify who owns each contribution, who may authorize its full loss, and who receives the benefit. The [federal E-SIGN Act, § 7001(h)][esign] recognizes certain transactions by electronic agents when their acts are legally attributable to a person. It leaves the attribution question open here.
- **Crypto licensing.** Map who can hold, release, redirect or block USDC. California’s [Digital Financial Assets Law][dfal] may require a license for covered activity with or on behalf of California residents. Review [control and transfer definitions][definitions], [licensing conditions][licensing] and the separate federal money transmission analysis in [FinCEN guidance, § 4.7][fincen].
- **Federal payment restrictions.** If the arrangement involves [unlawful internet gambling][unlawful], federal law restricts [knowing acceptance of certain payments by betting businesses][uigea] and provides for [criminal penalties][penalties].
- **USDC terms.** Outside the European Economic Area, [Circle’s USDC Terms, introduction and § 21(4)][circle] cover holders even without a Circle Mint account. Circle restricts gambling and its facilitation unless licensed and authorized both where the user is based and where the transaction takes place.

## Recommended next step

Test privately with free, nontransferable points that cannot be redeemed for money, compute or services. Give California counsel the proposed rules, a sample pair of endorsements, the judge's explanation and a diagram showing who controls the funds at each step. Ask counsel to assess the reciprocal commitments, eligibility for the award, the 3% fee, agent authority and any required approvals before a real-value pilot.

[kickstarter]: https://help.kickstarter.com/en-us/articles/16236566-what-are-the-basics
[yc]: https://www.ycombinator.com/deal
[gift]: https://codes.findlaw.com/ca/civil-code/civ-sect-1146/
[consideration]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=CIV&sectionNum=1605.
[substance]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=CIV&sectionNum=3528.
[ag]: https://oag.ca.gov/system/files/opinions/pdfs/23-1001_2.pdf#page=17
[western]: https://law.justia.com/cases/california/supreme-court/4th/13/475.html
[337a]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=PEN&sectionNum=337a.
[mistake]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=CIV&sectionNum=2224.
[consent]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=CIV&sectionNum=1565.
[damages]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=CIV&sectionNum=1671.
[ridgley]: https://law.justia.com/cases/california/supreme-court/4th/17/970.html
[unclaimed]: https://law.justia.com/codes/california/code-ccp/part-3/title-10/chapter-7/article-2/section-1516-5/
[27]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=PEN&sectionNum=27.
[778a]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=PEN&sectionNum=778a.
[337j]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=PEN&sectionNum=337j.
[disclosure]: https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?lawCode=BPC&sectionNum=17539.1.
[records]: https://law.justia.com/codes/california/code-bpc/division-7/part-3/chapter-1/article-2/section-17539-2/
[contests]: https://law.justia.com/codes/california/code-bpc/division-7/part-3/chapter-1/article-2/section-17539-3/
[esign]: https://www.law.cornell.edu/uscode/text/15/7001
[dfal]: https://dfpi.ca.gov/regulated-industries/digital-financial-assets/digital-financial-assets-law-frequently-asked-questions/
[definitions]: https://law.justia.com/codes/california/code-fin/division-1-25/chapter-1/section-3102/
[licensing]: https://law.justia.com/codes/california/code-fin/division-1-25/chapter-2/section-3201/
[fincen]: https://www.fincen.gov/system/files/2019-05/FinCEN%20Guidance%20CVC%20FINAL%20508.pdf#page=23
[unlawful]: https://www.law.cornell.edu/uscode/text/31/5362
[uigea]: https://www.law.cornell.edu/uscode/text/31/5363
[penalties]: https://www.law.cornell.edu/uscode/text/31/5366
[circle]: https://www.circle.com/legal/usdc-terms
