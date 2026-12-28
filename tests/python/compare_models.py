"""Reproduce the BSL temporal experiment with independent Python models on UCI Online Retail II."""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta
import hashlib
from importlib.metadata import version
import platform
import json
from pathlib import Path
import math

import numpy as np
from openpyxl import load_workbook
import pandas as pd
from scipy.special import expit
from sklearn.ensemble import RandomForestClassifier, HistGradientBoostingClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import average_precision_score, brier_score_loss, log_loss, roc_auc_score
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

SHA256 = "bcbe73b35f5b7babf197fb0cb983a11f5d9ff929078d4aa53d171b1f2df2e980"
FEATURES = ["Recency", "Frequency", "ActiveDays", "RecentOrders"]
DATES = [datetime.fromisoformat(i+"T23:59:59") for i in
         ["2011-05-31","2011-07-31","2011-08-31","2011-09-30","2011-10-31"]]


def load_orders(book: Path) -> pd.DataFrame:
    with book.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != SHA256:
            raise ValueError("The workbook is not the documented control copy")
    workbook = load_workbook(book, read_only=True, data_only=True)
    records = []
    first, last = DATES[0]-timedelta(days=90), DATES[-1]+timedelta(days=30)
    max_date = datetime.min
    try:
        for sheet in workbook:
            for invoice, _, _, _, moment, _, customer, *_ in sheet.iter_rows(min_row=2, values_only=True):
                if not isinstance(moment, datetime):
                    continue
                max_date = max(max_date, moment)
                if customer is None or invoice is None or not first < moment <= last:
                    continue
                invoice = str(invoice).strip()
                if not invoice or invoice.upper().startswith("C"):
                    continue
                customer_id = int(customer)
                if customer_id <= 0 or customer_id != float(customer):
                    raise ValueError("Invalid customer identifier")
                records.append((customer_id, invoice, moment))
    finally:
        workbook.close()
    if max_date < last:
        raise ValueError("The workbook does not cover the final target horizon")
    return pd.DataFrame(records, columns=["customer","invoice","moment"])


def snapshot(orders, cutoff):
    start = cutoff-timedelta(days=90)
    history = orders[(orders.moment > start) & (orders.moment <= cutoff)]
    per_invoice = history.groupby(["customer","invoice"], as_index=False).moment.max()
    groups = per_invoice.groupby("customer")
    result = pd.DataFrame({"Recency": (cutoff-groups.moment.max()).dt.total_seconds()/86400,
                           "Frequency": groups.size()})
    result["ActiveDays"] = per_invoice.assign(day=per_invoice.moment.dt.normalize()).groupby("customer").day.nunique()
    recent = per_invoice[per_invoice.moment > cutoff-timedelta(days=30)]
    result["RecentOrders"] = recent.groupby("customer").size().reindex(result.index, fill_value=0)
    future = orders[(orders.moment > cutoff) & (orders.moment <= cutoff+timedelta(days=30))]
    result["target"] = (~result.index.isin(future.customer)).astype(int)
    return result.sort_index()


def bsl_reference(x, y, parameters):
    """Independent vectorized implementation of the documented BSL gradient descent."""
    mu = np.round(x.mean(axis=0),14)
    sigma = np.sqrt(((x-mu)**2).mean(axis=0))
    sigma[sigma==0] = 1
    z = (x-mu)/sigma
    w = np.zeros(x.shape[1])
    bias, previous = 0., None
    epochs = 0
    for epoch in range(1, parameters["ЛимитЭпох"]+2):
        p = np.clip(expit(np.clip(z@w+bias,-30,30)),1e-9,1-1e-9)
        loss = -(y*np.log(p)+(1-y)*np.log1p(-p)).mean()+parameters["Лямбда"]*(w@w)
        if epoch > parameters["ЛимитЭпох"] or previous is not None and abs(loss-previous)<parameters["Допуск"]:
            break
        previous = loss
        residual = p-y
        w = np.round(w-parameters["Шаг"]*(z.T@residual/len(y)+2*parameters["Лямбда"]*w),14)
        bias = round(bias-parameters["Шаг"]*residual.mean(),14)
        epochs = epoch
    return mu,sigma,w,bias,epochs,loss


def metrics(data, values, probability=True):
    y = data.target.to_numpy()
    k = math.ceil(len(y)*.1)
    top = np.lexsort((data.index.to_numpy(),-values))[:k]
    hits = int(y[top].sum())
    result = {"n": len(y), "positives": int(y.sum()), "selected": k, "hits": hits,
              "precision_at_10pct": hits/k, "recall_at_10pct": hits/y.sum(),
              "lift_at_10pct": (hits/k)/(y.mean()),
              "roc_auc": roc_auc_score(y,values), "average_precision": average_precision_score(y,values)}
    if probability:
        result.update(brier=brier_score_loss(y,values),log_loss=log_loss(y,values))
    return result


def compare(book: Path, bsl_json: Path):
    data = load_orders(book)
    slices = [snapshot(data,d) for d in DATES]
    training = slices[0]
    bsl = json.loads(bsl_json.read_text(encoding="utf-8-sig"))
    report = {"source_sha256": SHA256, "training_date": DATES[0].isoformat(),
              "python": platform.python_version(), "packages": {name: version(name) for name in ("numpy","pandas","scipy","scikit-learn","openpyxl")},
              "features": FEATURES, "training_n": len(training), "parity": {}, "holdouts": {}}
    models = {}
    for cols in (2,4):
        source = bsl[f"Модель{cols}"]
        x = training[FEATURES[:cols]].to_numpy(dtype=float)
        mu,sd,w,bias,epochs,loss = bsl_reference(x,training.target.to_numpy(),source)
        diff = {"mean_max_abs": float(np.max(np.abs(mu-source["Мю"]))),
                "std_max_abs": float(np.max(np.abs(sd-source["Сигма"]))),
                "weight_max_abs": float(np.max(np.abs(w-source["Коэф"]))),
                "bias_abs": abs(bias-source["Смещение"]),
                "loss_abs": abs(loss-source["Потери"]), "epochs": epochs, "bsl_epochs": source["ЭпохФакт"]}
        # Compare independently fitted parameters, then compare holdout predictions and aggregate metrics with recorded BSL.
        diff["training_parity"] = all(diff[k] < 1e-8 for k in ("mean_max_abs","std_max_abs","weight_max_abs","bias_abs","loss_abs")) and epochs==source["ЭпохФакт"] and len(training)==source["N"]
        report["parity"][f"bsl_model_{cols}"] = diff
        models[f"bsl_reference_{cols}"] = (cols,lambda v,m=mu,s=sd,a=w,b=bias: expit(np.clip((v-m)/s@a+b,-30,30)))
    for name,model in [
        ("sklearn_logistic",make_pipeline(StandardScaler(),LogisticRegression(max_iter=1000,random_state=42))),
        ("random_forest",RandomForestClassifier(n_estimators=200,max_depth=6,min_samples_leaf=15,random_state=42,n_jobs=2)),
        ("hist_gradient_boosting",HistGradientBoostingClassifier(max_iter=100,max_leaf_nodes=15,min_samples_leaf=30,l2_regularization=1,random_state=42)),
    ]:
        model.fit(training[FEATURES],training.target)
        models[name] = (4,lambda v,m=model: m.predict_proba(pd.DataFrame(v,columns=FEATURES))[:,1])
    for cutoff, cohort, control in zip(DATES[1:],slices[1:],bsl["Контроль"]):
        scores = {"recency": metrics(cohort,cohort.Recency.to_numpy(),False)}
        for name,(cols,predict) in models.items():
            value = predict(cohort[FEATURES[:cols]].to_numpy(dtype=float))
            scores[name] = metrics(cohort,value)
        parity = {}
        for cols in (2,4):
            observed=scores[f"bsl_reference_{cols}"]
            expected=control[f"Модель{cols}"]
            ranked=expected["Регрессия"]
            parity[str(cols)]={"counts_and_hits": (observed["n"],observed["positives"],observed["selected"],observed["hits"])==(ranked["Всего"],ranked["ВсегоУшло"],ranked["РазмерГруппы"],ranked["УшлоВГруппе"]),
                            "brier_abs": abs(observed["brier"]-expected["Brier"]),
                            "log_loss_abs": abs(observed["log_loss"]-expected["LogLoss"])}
        report["holdouts"][cutoff.isoformat()] = {"metrics": scores,"bsl_parity":parity}
    return report


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--book",required=True,type=Path)
    parser.add_argument("--bsl",type=Path,default=Path("docs/results/temporal-2011.json"))
    parser.add_argument("--output",required=True,type=Path)
    args=parser.parse_args()
    result=compare(args.book,args.bsl)
    args.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(result["parity"],indent=2))
    print("Cohorts:",[(k,v["metrics"]["recency"]["n"]) for k,v in result["holdouts"].items()])
    if not all(item["training_parity"] for item in result["parity"].values()):
        raise SystemExit("Training parity failed")
    if not all(row["counts_and_hits"] and row["brier_abs"]<1e-8 and row["log_loss_abs"]<1e-8
               for point in result["holdouts"].values() for row in point["bsl_parity"].values()):
        raise SystemExit("Holdout parity failed")
